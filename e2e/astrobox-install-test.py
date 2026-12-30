#!/usr/bin/env python3
"""End-to-end test: AstroBox companion core -> emulated band over Bluetooth bridge.

Requires:
  - `boot-p67-bt.sh` already running (H4 HCI on 127.0.0.1:5560)
  - `mab_session` built against libmirage_astrobox.a (see companion/README.md)

Usage:
  python3 astrobox-install-test.py [package.bin] [--port 5560] [--state DIR]

With no package argument, only connect + list watchfaces / quick apps are run.
"""
import argparse
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PORT = 5560
AUTH = "d8c3ac9607212d61610745828d0b564b"
BAND = "C0:FF:EE:15:03:01"

ap = argparse.ArgumentParser(description=__doc__)
ap.add_argument("package", nargs="?", help="watchface .bin/.mwz or .rpk to install")
ap.add_argument("--port", type=int, default=PORT)
ap.add_argument("--state", default=os.path.join(HERE, ".run-bt", "astrobox-state"))
ap.add_argument("--cli", default=os.path.join(HERE, ".run-bt", "mab_session"))
ap.add_argument("--kind", default="watchface", choices=["watchface", "quickapp"])
args = ap.parse_args()

cli = args.cli
if not os.path.exists(cli):
    sys.exit(f"找不到 {cli}；先按 companion/README.md 编译 mab_session")

mab = subprocess.Popen([cli], stdin=subprocess.PIPE,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def call(method, params=None, timeout=120):
    mab.stdin.write(json.dumps({"method": method, "params": params or {}}) + "\n")
    mab.stdin.flush()
    t0 = time.time()
    while time.time() - t0 < timeout:
        line = mab.stdout.readline()
        if not line:
            break
        line = line.rstrip()
        if line.startswith("[cb] "):
            msg = json.loads(line[5:])
            if msg.get("type") == "result":
                print(f"  <- {method}: ok={msg.get('ok')} "
                      f"{json.dumps(msg.get('result', msg.get('error')), ensure_ascii=False)[:500]}",
                      flush=True)
                return msg
            if msg.get("type") == "progress":
                pct = int(msg.get("progress", 0) * 100)
                if pct % 10 == 0 or pct == 100:
                    print(f"  .. {msg.get('message')} ({pct}%)", flush=True)
            elif msg.get("type") == "log" and msg.get("target") == "emubt":
                print(f"  [emubt] {msg.get('message')}", flush=True)
    return {"ok": False, "error": "timeout"}


try:
    print("=== 1) connect ===", flush=True)
    r = call("connect", {"host": "127.0.0.1", "port": args.port,
                         "authKey": AUTH, "stateDir": args.state,
                         "bandAddr": BAND, "timeoutSecs": 60})
    if not r.get("ok"):
        sys.exit(1)
    print("=== 2) watchfaces ===", flush=True)
    call("watchfaces", timeout=20)
    print("=== 3) quickApps ===", flush=True)
    call("quickApps", timeout=20)
    if args.package:
        print(f"=== 4) install ({args.kind}: {args.package}) ===", flush=True)
        call("install", {"path": os.path.abspath(args.package), "kind": args.kind},
             timeout=180)
        print("=== 5) watchfaces (after) ===", flush=True)
        call("watchfaces", timeout=20)
finally:
    try:
        mab.stdin.close()
    except Exception:
        pass
    mab.terminate()
    try:
        mab.wait(timeout=3)
    except subprocess.TimeoutExpired:
        mab.kill()
