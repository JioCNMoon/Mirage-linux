#!/bin/bash
# 启动 p67（小米手环 10 Pro）模拟器并开启 AstroBox 蓝牙桥。
#
# QEMU 的 bes.btss 暴露标准 H4 HCI 控制器到 127.0.0.1:<BT_PORT>，
# AstroBox companion core（或 Mirage 内置 Companion）通过 TCP 连接它，
# 即可用完整的表盘 / 快应用 / Canopus 安装流程，无需自己实现 BLE 协议。
#
# 用法：
#   ./boot-p67-bt.sh [vela_ap.bin] [vela_resource.bin] [BT_PORT]
# 环境变量：
#   VELA_AP / VELA_RESOURCE / MIRAGE_QEMU / BOOT_SECS / STATE_DIR
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
PORT="${3:-5560}"
WORK="$HERE/.run-bt"
STATE="${STATE_DIR:-$WORK/astrobox-state}"

find_qemu() {
    local p
    [[ -n "${MIRAGE_QEMU:-}" && -f "${MIRAGE_QEMU}" ]] && { printf '%s' "${MIRAGE_QEMU}"; return 0; }
    for p in "$HERE/../bin/qemu-system-arm" "$REPO/../qemu-miwear-linux/bin/qemu-system-arm"; do
        [[ -f "$p" ]] && { printf '%s' "$p"; return 0; }
    done
    return 1
}
find_firmware() {
    local p
    if [[ $# -ge 1 && -n "${1:-}" && -f "$1" ]]; then printf '%s' "$1"; return 0; fi
    [[ -n "${VELA_AP:-}" && -f "${VELA_AP}" ]] && { printf '%s' "${VELA_AP}"; return 0; }
    for p in \
        "$REPO/../Miband-qemu-simulator-linux/models/band10pro/firmware/vela_ap.bin" \
        "$REPO/../models/band10pro/firmware/vela_ap.bin" \
        "$HERE/vela_ap.bin"; do
        [[ -f "$p" ]] && { printf '%s' "$p"; return 0; }
    done
    return 1
}
find_resource() {
    local p
    if [[ $# -ge 1 && -n "${1:-}" && -f "$1" ]]; then printf '%s' "$1"; return 0; fi
    [[ -n "${VELA_RESOURCE:-}" && -f "${VELA_RESOURCE}" ]] && { printf '%s' "${VELA_RESOURCE}"; return 0; }
    for p in \
        "$REPO/../Miband-qemu-simulator-linux/models/band10pro/firmware/vela_resource.bin" \
        "$REPO/../models/band10pro/firmware/vela_resource.bin" \
        "$HERE/vela_resource.bin"; do
        [[ -f "$p" ]] && { printf '%s' "$p"; return 0; }
    done
    return 1
}

if ! QEMU=$(find_qemu); then
    echo "错误：找不到 qemu-system-arm（设 MIRAGE_QEMU 或把 qemu-miwear-linux 放同级目录）" >&2
    exit 1
fi
if ! AP=$(find_firmware "${1:-}"); then
    echo "错误：找不到 vela_ap.bin（设 VELA_AP 或作为参数传入；原厂固件不随仓库分发）" >&2
    exit 1
fi
RES=$(find_resource "${2:-}" || true)
mkdir -p "$WORK" "$STATE"

# 带资源分区 + 已绑定 /data 的 NAND（只生成一次）
NAND="$WORK/nand.img"
if [ ! -f "$NAND" ]; then
    echo "准备 NAND 镜像（vela_resource + BindSeed 绑定数据）..."
    RES_ARG=()
    [ -n "$RES" ] && RES_ARG=(--resource "$RES")
    python3 "$HERE/prepare-p67-nand.py" --out "$NAND" "${RES_ARG[@]}" \
        --link-keys-out "$STATE/link-keys"
fi
[ -f "$STATE/link-keys" ] || printf 'C0:FF:EE:15:03:01=f3f7259bdd62752b186ea0a7c5108bfd\n' > "$STATE/link-keys"
[ -f "$WORK/nor.img" ] || truncate -s $((16*1024*1024)) "$WORK/nor.img"

echo "引导 p67 + AstroBox 蓝牙桥：127.0.0.1:$PORT"
echo "companion stateDir: $STATE  (authKey=d8c3ac9607212d61610745828d0b564b)"
echo "---- 串口日志（console = UART2），Ctrl-C / ${BOOT_SECS:-600}s 后结束 ----"

exec timeout "${BOOT_SECS:-600}" "$QEMU" \
  -M miwear,profile=p67,flash-image="$WORK/nor.img",nand-image="$NAND" \
  -kernel "$AP" \
  -chardev "socket,id=bt,host=127.0.0.1,port=$PORT,server=on,wait=off" \
  -global driver=bes.btss,property=chardev,value=bt \
  -display none -monitor none -no-reboot \
  -serial "file:$WORK/uart0.log" \
  -serial "file:$WORK/uart1.log" \
  -serial stdio
