#!/usr/bin/env python3
"""Prepare a p67 (Band 10 Pro) SPI-NAND image for AstroBox companion connections.

Combines two things that Mirage normally does in Swift (ImageBuilder + BindSeed):
  1. Write vela_resource.bin into the "resource" romfs partition (pages 0..0x19000).
  2. Write a bound /data YAFFS2 tree (persist.db, miwear_record.db, bt_storage.db)
     at dataFirstPage = 0x19000, using MirageKit's BindTemplate files.
  3. Emit the matching `link-keys` file for AstroBox's emu HCI bridge.

Only the default template keys are used, so the emitted authKey / linkKey are
the well-known BindTemplate values. Override with --auth-key / --link-key if you
have your own bound credentials.

Usage:
  prepare-p67-nand.py --resource /path/to/vela_resource.bin \
      --out nand.img --link-keys-out state/link-keys
"""
import argparse
import os
import struct
import sys

PAGE, OOB, PPB, BLOCKS = 2048, 64, 64, 4096
STRIDE = PAGE + OOB
RESOURCE_PAGES = 0x19000          # p67 "resource" partition, 102400 pages
DATA_FIRST = RESOURCE_PAGES       # p67 "nand_data" starts right after
YAFFS_DATA = PAGE - 16            # inband tags occupy the last 16 bytes

DEFAULT_TEMPLATE = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "..", "share", "MirageKit_MirageKit.resources", "BindTemplate")
DEFAULT_AUTH_KEY = "d8c3ac9607212d61610745828d0b564b"
DEFAULT_LINK_KEY = "f3f7259bdd62752b186ea0a7c5108bfd"
DEFAULT_BAND_ADDR = "C0:FF:EE:15:03:01"


def yaffs_header(otype, parent, name, size, mode=0o644):
    h = bytearray([0xFF] * YAFFS_DATA)
    struct.pack_into("<II", h, 0, otype, parent)
    raw = name.encode()
    h[10:10 + len(raw)] = raw
    h[10 + len(raw)] = 0
    struct.pack_into("<6I", h, 268, mode, 0, 0, 946684800, 946684800, 946684800)
    struct.pack_into("<II", h, 292, size & 0xFFFFFFFF, 0xFFFFFFFF)
    struct.pack_into("<7I", h, 460, 0, 946684800, 0, 946684800, 0, 946684800, 0)
    return bytes(h)


def write_page(f, index, payload, obj, chunk, nbytes, seq):
    page = bytearray([0xFF] * STRIDE)
    page[:len(payload)] = payload
    page[PAGE - 16:PAGE] = struct.pack("<IIII", seq, obj, chunk, nbytes)
    f.seek(index * STRIDE)
    f.write(page)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", required=True, help="NAND image path (528 MiB)")
    ap.add_argument("--resource", help="vela_resource.bin (romfs at page 0)")
    ap.add_argument("--template", default=DEFAULT_TEMPLATE,
                    help="directory with MirageKit BindTemplate db files")
    ap.add_argument("--auth-key", default=DEFAULT_AUTH_KEY)
    ap.add_argument("--link-key", default=DEFAULT_LINK_KEY)
    ap.add_argument("--band-addr", default=DEFAULT_BAND_ADDR)
    ap.add_argument("--link-keys-out", help="write AstroBox stateDir/link-keys here")
    args = ap.parse_args()

    full = BLOCKS * PPB * STRIDE
    # Erased NAND is 0xFF in BOTH the main area and the OOB spare area.
    # Sparse truncate() would leave OOB as 0x00, which the firmware reads as
    # bad-block markers (yaffs: "no more erased blocks" -> LowStorage).
    erased_chunk = b"\xff" * (STRIDE * 4096)
    with open(args.out, "wb") as f:
        for _ in range(full // len(erased_chunk)):
            f.write(erased_chunk)
        if args.resource:
            res = open(args.resource, "rb").read()
            if len(res) > RESOURCE_PAGES * PAGE:
                sys.exit("resource image too large")
            for p in range((len(res) + PAGE - 1) // PAGE):
                chunk = res[p * PAGE:(p + 1) * PAGE].ljust(PAGE, b"\xff")
                f.seek(p * STRIDE)
                f.write(chunk)
            print(f"resource: {len(res)} bytes at page 0", flush=True)

        def read_tpl(name):
            path = os.path.join(args.template, name)
            data = open(path, "rb").read()
            # The templates embed the default auth/link keys as raw hex bytes.
            if name == "persist.db":
                data = data.replace(bytes.fromhex(DEFAULT_AUTH_KEY), bytes.fromhex(args.auth_key))
            elif name == "miwear_record.db":
                data = data.replace(bytes.fromhex(DEFAULT_AUTH_KEY), bytes.fromhex(args.auth_key))
            elif name == "bt_storage.db":
                data = data.replace(bytes.fromhex(DEFAULT_LINK_KEY), bytes.fromhex(args.link_key))
            return data

        objects = [
            ("dir", 258, 1, "misc", b""),
            ("dir", 259, 258, "bt", b""),
            ("file", 257, 1, "persist.db", read_tpl("persist.db")),
            ("file", 260, 259, "miwear_record.db", read_tpl("miwear_record.db")),
            ("file", 261, 259, "bt_storage.db", read_tpl("bt_storage.db")),
        ]
        chunks = []
        for kind, oid, parent, name, data in objects:
            if kind == "dir":
                chunks.append((yaffs_header(3, parent, name, 0xFFFFFFFF, 0o755),
                               oid | (3 << 28), 0x80000000 | parent, 0))
            else:
                chunks.append((yaffs_header(1, parent, name, len(data)),
                               oid | (1 << 28), 0x80000000 | parent, len(data)))
                off, idx = 0, 1
                while off < len(data):
                    part = data[off:off + YAFFS_DATA]
                    chunks.append((part, oid, idx, len(part)))
                    off += YAFFS_DATA
                    idx += 1
        for i, (payload, obj, chunk, nbytes) in enumerate(chunks):
            write_page(f, DATA_FIRST + i, payload, obj, chunk, nbytes,
                       0x1001 + (i // PPB))
        print(f"/data bound tree: {len(chunks)} YAFFS pages at page {DATA_FIRST}", flush=True)

    if args.link_keys_out:
        os.makedirs(os.path.dirname(os.path.abspath(args.link_keys_out)), exist_ok=True)
        with open(args.link_keys_out, "w") as f:
            f.write(f"{args.band_addr}={args.link_key}\n")
        print(f"link-keys: {args.link_keys_out}", flush=True)


if __name__ == "__main__":
    main()
