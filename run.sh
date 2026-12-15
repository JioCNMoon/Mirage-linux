#!/bin/bash
# Mirage Linux 版一键启动脚本（健壮版）
# 移植产物目录：本脚本所在目录
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

# ── Swift 6.1 运行时定位 ────────────────────────────────────────────────────
# 上游 Mirage 二进制动态链接 Swift 运行库（libswiftCore / libswiftObservation /
# Foundation / dispatch 等）。这些库不在本仓库内，需本机安装 Swift 6.1。
# 按以下优先级探测，命中第一个包含 libswiftCore.so 的目录：
#   1) 环境变量 SWIFT_HOME / SWIFT_ROOT（显式指定，优先级最高）
#   2) PATH 里的 swift 命令反向推导其安装根目录
#   3) 常见安装位置：/opt/swift-6.1、/opt/swift、/usr/local/swift
# 全部落空时给出明确安装指引，而不是让 ld.so 抛出晦涩的 "not found"。
find_swift_root() {
    local candidates=() d bindir root
    [[ -n "${SWIFT_HOME:-}" ]] && candidates+=("$SWIFT_HOME")
    [[ -n "${SWIFT_ROOT:-}" ]] && candidates+=("$SWIFT_ROOT")
    if d=$(command -v swift 2>/dev/null); then
        bindir=$(cd "$(dirname "$d")" && pwd)
        root=$(dirname "$bindir")
        candidates+=("$root")                 # <root>/usr/bin -> <root>/usr
        candidates+=("$(dirname "$root")")    # -> <root>
    fi
    candidates+=(/opt/swift-6.1 /opt/swift /usr/local/swift /usr/local)

    for d in "${candidates[@]}"; do
        [[ -n "$d" && -d "$d" ]] || continue
        if find "$d" -maxdepth 4 -name 'libswiftCore.so' -print -quit 2>/dev/null | grep -q .; then
            printf '%s' "$d"
            return 0
        fi
    done
    return 1
}

MIRAGE="$HERE/bin/Mirage"

# ── QEMU 核心定位（拆仓后解耦）─────────────────────────────────────────────
# QEMU 核心现在位于独立仓库 JioCNMoon/qemu-miwear-linux，不再随 Mirage 打包。
# 按以下优先级探测（命中第一个可执行 qemu-system-arm）：
#   1) 环境变量 MIRAGE_QEMU（显式指定，优先级最高）
#   2) 本仓库内 bin/qemu-system-arm（兼容旧版一体包）
#   3) 同级目录的兄弟仓库 ../qemu-miwear-linux/bin/qemu-system-arm
find_qemu() {
    local q
    [[ -n "${MIRAGE_QEMU:-}" && -x "$MIRAGE_QEMU" ]] && { printf '%s' "$MIRAGE_QEMU"; return 0; }
    q="$HERE/bin/qemu-system-arm"
    [[ -x "$q" ]] && { printf '%s' "$q"; return 0; }
    q="$HERE/../qemu-miwear-linux/bin/qemu-system-arm"
    [[ -x "$q" ]] && { printf '%s' "$(cd "$(dirname "$q")" && pwd)/$(basename "$q")"; return 0; }
    return 1
}

if QEMU=$(find_qemu); then
    :
else
    cat >&2 <<'EOF'
错误：找不到 QEMU 核心 qemu-system-arm。
Mirage 的 GUI 与 QEMU 核心已拆分为两个独立仓库，请任选一种方式提供核心：

  1) 克隆核心仓库到本仓库同级目录（推荐）：
       git clone https://github.com/JioCNMoon/qemu-miwear-linux.git ../qemu-miwear-linux
  2) 或用环境变量显式指定路径：
       export MIRAGE_QEMU=/路径/to/qemu-miwear-linux/bin/qemu-system-arm
EOF
    exit 1
fi

# 让 Mirage 找到 qemu-system-arm（Settings 里也可手动指定路径）
export PATH="$(dirname "$QEMU"):$PATH"
export MIRAGE_QEMU="$QEMU"

[[ -x "$MIRAGE" ]] || { echo "错误：缺少 Mirage 二进制 $MIRAGE" >&2; exit 1; }

# 定位 Swift 运行时
if SWIFT_ROOT_FOUND=$(find_swift_root); then
    SWIFT_USR="$SWIFT_ROOT_FOUND"
    [[ -d "$SWIFT_ROOT_FOUND/usr/lib/swift/linux" ]] && SWIFT_USR="$SWIFT_ROOT_FOUND/usr"
    export PATH="$SWIFT_USR/bin:$PATH"
    export LD_LIBRARY_PATH="$SWIFT_USR/lib/swift/linux${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    echo "Swift 运行时: $SWIFT_USR"
elif ldconfig -p 2>/dev/null | grep -q 'libswiftCore.so'; then
    echo "Swift 运行时: 系统默认路径 (ldconfig)"
else
    cat >&2 <<'EOF'
错误：找不到 Swift 6.1 运行时（libswiftCore.so）。
Mirage 二进制动态链接 Swift 运行库，这些库不随本仓库分发，需本机安装。

请任选一种方式后重试：
  1) 安装 Swift 6.1（与官方 CI 一致）：
       从 https://swift.org/downloads/ 下载 Ubuntu 24.04 的 6.1 版本，解压后
       export SWIFT_HOME=/你的/解压根目录
  2) 已安装则显式指定：
       export SWIFT_HOME=/opt/swift-6.1   # 该目录下应有 usr/lib/swift/linux
  3) 让 swift 命令在 PATH 中，本脚本会自动反推其安装根目录。
EOF
    exit 1
fi

echo "Mirage Linux (GTK4) — $("$QEMU" --version 2>/dev/null | head -1)"
exec "$MIRAGE" "$@"
