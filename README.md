# Mirage（Linux 移植版 · GUI 管理器）

小米手环 / MiBand 系列固件与模拟器的图形化管理器 Mirage，从官方跨平台源码（SwiftCrossUI + GtkBackend）移植到 Linux 的可运行版本。

这个仓库**只包含 Mirage GUI 管理器本体**。它依赖的 QEMU 核心已拆分为独立仓库：[JioCNMoon/qemu-miwear-linux](https://github.com/JioCNMoon/qemu-miwear-linux)。

> 本仓库由 `Miband-qemu-simulator-linux` 拆分而来：此前 Mirage GUI 与 QEMU 核心被放在同一个 `mirage-linux-port/` 子目录，现已按你的要求拆成两个独立仓库。历史移植细节见 [`PORT-NOTES.md`](PORT-NOTES.md)。

## 内容

| 路径 | 说明 |
|---|---|
| `bin/Mirage` | Mirage GTK4 版（SwiftCrossUI + GtkBackend），46MB ELF，动态链接 Swift 6.1 运行库 |
| `run.sh` | 一键启动脚本（自动定位 Swift 运行时 + QEMU 核心） |
| `companion/` | AstroBoxBridge/CEF companion core 的 Linux 构建脚本与源码快照 |
| `e2e/` | 端到端固件引导脚本 `boot-p67.sh` 与实测样例日志 |
| `share/` | 两处上游 bug 修复的源码快照 + 资源（图标、BindTemplate db） |
| `PORT-NOTES.md` | 完整移植记录（原文，含拆仓前的历史描述） |

## 快速开始

```bash
# 1) 提供 QEMU 核心（三选一，run.sh 会自动探测）
git clone https://github.com/JioCNMoon/qemu-miwear-linux.git ../qemu-miwear-linux   # 推荐：放同级目录
#   或 export MIRAGE_QEMU=/路径/to/qemu-miwear-linux/bin/qemu-system-arm
#   或把 qemu-system-arm 放到本仓库 bin/ 下（兼容旧版）

# 2) 准备 Swift 6.1 运行时（libswiftCore.so，不随仓库分发，约 840MB）
#    从 https://swift.org/downloads/ 下载 Ubuntu 24.04 的 6.1 版本
export SWIFT_HOME=/你的/解压根目录       # 该目录下应有 usr/lib/swift/linux

# 3) 启动
./run.sh
```

`run.sh` 探测顺序：
- **QEMU**：`MIRAGE_QEMU` 环境变量 → 本仓库 `bin/` → 同级 `../qemu-miwear-linux/bin/`
- **Swift**：`SWIFT_HOME`/`SWIFT_ROOT` → PATH 反推 → `/opt/swift-6.1` 等常见路径 → `ldconfig`

## 功能

- Mirage 是固件/模拟器管理器：新建设备 → 选 Profile（Smart Band 10 Pro / Watch S5 等）→ 导入官方固件包 → 启动 → VNC 看屏幕、QMP/NSH 调试。
- **UI 布局修复（2026-12-15）**：侧边栏按钮从 GTK4 下的竖排单字改回对齐 macOS 原版的 "New Device" 按钮 + "Filter" 菜单。源码快照见 `share/HubView.swift`。
- **AstroBox 蓝牙桥接入（2026-12-30，已端到端实测）**：模拟器手环通过标准 H4 HCI over TCP 接入 AstroBox companion core，复用完整表盘 / 快应用 / Canopus 安装流程（实测 4.8MB 包装入成功，详见 [`e2e/README-AstroBox接入.md`](e2e/README-AstroBox接入.md)）。
- 固件包需自行从 MiWear Firmware Archives 获取（Mirage 不内置固件）。

## 移植与许可证

- 移植日期：2026-12-14；环境 Ubuntu 24.04 + Swift 6.1（与官方 CI 一致）。
- 上游两处 bug 修复（Runtime/DeviceSession.swift、DeviceSessionLaunchTests.swift）见 `PORT-NOTES.md` §三，原始文件备份在 `share/`。
- Mirage 本体许可证以官方仓库为准（AGPL-3.0）。本仓库仅分发移植后的二进制与快照，版权归原作者所有。
