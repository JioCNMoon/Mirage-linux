# 让模拟器里的手环接入 AstroBox 安装资源

## 结论：可以，而且这就是 Mirage 的原生设计

上游 Mirage / AstroBox-NG 本来就有完整的「虚拟射频 → companion core」链路，
不需要自己实现 BLE 协议或猜包格式：

```
Mirage GUI / companion core (AstroBoxBridge + corelib)
        │  emu::bridge().attach("127.0.0.1", 5560, link-keys)
        │  H4 HCI over TCP (标准蓝牙主机控制器接口)
        ▼
qemu-miwear bes.btss 虚拟射频 (−chardev socket + bes.btss,chardev=bt)
        │  SPP / RFCOMM channel 5
        ▼
模拟器里的 p67 固件 (bluetoothd / miwear_bluetooth)
        │  Xiaomi MI Wear 协议 (auth / MASS install / watchfaces / quickApps)
        ▼
表盘、快应用、Canopus 原生应用安装完成
```

`AstroBoxService` + `AppsTab.swift` 已提供图形化入口：Connect → Install（`.canopus` / `.rpk` / 表盘 `.bin`、`.mwz`）→ Watchfaces / Quick Apps 管理。
`StageView.swift` 的「使用 AstroBox 连接」还能把会话转交给外部 AstroBox 桌面端。

## 实测结果（2026-12-30，Linux）

打通了从 HCI 到 MASS 安装的**完整闭环**，不是只编译通过：

| 步骤 | 实测结果 |
|---|---|
| HCI 桥 | `bridge up: local C0:FF:EE:00:00:01, ACL 1021 bytes` |
| 蓝牙连接 | `connection complete: status 0x00` → `link key request: stored key` → `authentication complete: status 0x00` → `encryption change: status 0x00` |
| SPP | `SDP: SPP on RFCOMM channel(s) [5]` → `SPP open on RFCOMM channel 5` |
| 协议认证 | `authenticated with Xiaomi Band (C0:FF:EE:15:03:01)` |
| 设备信息 | `firmwareVersion 3.101.043`, `model M2551B1`, `battery 81%` |
| 表盘列表 | 读出 `vela_resource.bin` 内置表盘（流沙、扩容经典数据、天气表盘、幻境流彩…） |
| **安装资源** | **`veladoom-installer-p67_v30.bin` (4,788,425 B) → `ok: true`, `watchfaceId: VelaDoom0000`, 390 分片, 35.3s** |

## 三个必要条件（缺一个都会卡住）

1. **QEMU 必须开蓝牙桥**
   ```
   -chardev socket,id=bt,host=127.0.0.1,port=5560,server=on,wait=off
   -global driver=bes.btss,property=chardev,value=bt
   ```
   `boot-p67-bt.sh` 已自动加上。

2. **NAND 必须带 `vela_resource.bin` + 已绑定 /data**
   - 只有空 NAND 时，安装会返回 `install prepare failed with status: LowStorage`，
     日志出现 `yaffs tragedy: no more erased blocks`。
   - `prepare-p67-nand.py` 一次性生成：resource 分区写 `vela_resource.bin`，
     `/data` 写 MirageKit `BindTemplate` 的 `persist.db` / `miwear_record.db` / `bt_storage.db`（YAFFS2 格式）。
   - 默认凭据：
     - `authKey = d8c3ac9607212d61610745828d0b564b`
     - `bandAddr = C0:FF:EE:15:03:01`
     - `linkKey = f3f7259bdd62752b186ea0a7c5108bfd`

3. **AstroBox 侧 link-keys 必须与固件匹配**
   `stateDir/link-keys` 写入 `C0:FF:EE:15:03:01=f3f7259bdd62752b186ea0a7c5108bfd`。
   若缺失，会走新配对流程，固件因已有 bond 而返回 `simple pairing complete: status 0x05`
   （`pairing was declined on the band`）。`prepare-p67-nand.py --link-keys-out` 会自动生成。

## 用法 A：命令行一键验证（无需 GUI）

```bash
cd e2e

# 终端 1：启动带蓝牙桥的模拟器（首次会生成 528MB NAND，约数秒）
./boot-p67-bt.sh

# 终端 2：按 companion/README.md 编译 libmirage_astrobox.a 后，编译 CLI 并测试安装
./build-mab-session.sh
python3 astrobox-install-test.py /path/to/watchface.bin
# 或安装快应用：python3 astrobox-install-test.py /path/to/app.rpk --kind quickapp
```

## 用法 B：Mirage GUI（companion 版）

1. 用 `MIRAGE_LINUX_COMPANION=1 swift build --product Mirage` 构建（见 `companion/README.md`）
2. 新建设备时勾选 **Bound to a phone** 与 **Bluetooth bridge for companion apps**
3. 启动设备，打开 **Inspector → Apps**
4. 点 **Connect**，出现设备型号/固件/电量后，点 **Install → Choose…** 选择资源包
5. 可直接在 Watchfaces / Quick Apps 列表里 Use / Remove / Open / Launch

## 排错备忘

- **连接一直是 `Connection refused`**：不要先用端口探测 socket 连接 QEMU 的 chardev 再让 companion 连，
  先等 QEMU 启动约 4 秒再启动 companion（companion 自带 attach 重试）。
- **第一次 page 超时 `status 0x04`**：偶发，companion 会自动重试第二次并成功。
- **LowStorage**：NAND 缺 `vela_resource.bin` 或 `/data` YAFFS 未初始化。特别注意 NAND 的 **OOB 必须全为 0xFF**
  （用 `truncate` 建稀疏文件会留下 0x00，固件将其当成坏块标记，触发 `no more erased blocks`）；
  `prepare-p67-nand.py` 已显式按 0xFF 初始化整盘。
- **`Address already in use`**：上次 QEMU 残留，`boot-p67-bt.sh` 会失败但旧进程仍占着 5560；
  先 `pkill -f 'qemu-system-arm.*port=5560'` 再重启，否则会误连到旧镜像。
- **`pairing was declined`**：`stateDir/link-keys` 与 `bt_storage.db` 的 link key 不一致。
- **BLE 与 SPP**：`emu::bridge` 走的是经典蓝牙 SPP（RFCOMM channel 5），不是 BLE GATT；
  上游 `Router` 只在 `connectType != BLE` 时把设备路由到模拟桥。
