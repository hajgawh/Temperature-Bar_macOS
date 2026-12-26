<div align="center">

中文 | [English](README.en.md)

# Temperature Bar

**在 macOS 菜单栏用一条彩色胶囊，实时显示 MacBook 电池温度**

![Temperature Bar 截图](docs/hero.png)

![Platform](https://img.shields.io/badge/macOS-13%2B-black?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-blue.svg)

[功能](#-功能) · [温度映射](#-温度映射) · [安装](#-安装) · [工作原理](#-工作原理) · [Roadmap](#-roadmap)

</div>

---

## ✨ 功能

- 🌡️ **一眼读温度**：胶囊进度条 + 分级配色，爆表时呼吸闪烁警告（开启"减弱动态效果"时自动关闭动画）
- 🧲 **不再边界闪烁**：档位带 0.3 °C 迟滞，读数经指数平滑，在 39.9/40.0 附近抖动不会红紫来回切
- 🔢 **可选数值**：在条旁显示温度数值（如 `36.8°`），支持 °C / °F
- 📈 **迷你曲线**：最近 30 分钟整机功耗（左轴，W）与所选电池温度（右轴，°C / °F）同图显示，图上方显示当前功耗和充电状态
- 🔋 **双电芯可选**：读取 Apple Silicon 的两个电池温度传感器（TB1T / TB2T），可切换 Battery 1 / Battery 2 / 两者取最大值；本机没有的传感器自动置灰
- 🛟 **自动兜底**：SMC 读不到时退回 IORegistry 的电池温度（公开接口）
- 🎨 **可配置**：设置窗口（⌘,）可调刷新间隔、温度阈值、单位、配色（含红绿色弱友好配色）
- 🪟 **Liquid Glass**：macOS 26+ 自动使用系统玻璃材质（`NSGlassEffectView`），旧系统降级为半透明胶囊
- 🚀 **登录自启**：基于 `SMAppService`，需要批准时会引导到系统设置
- ♿ **无障碍**：支持 VoiceOver 朗读当前温度与传感器详情
- 🌐 **中英双语**：跟随系统语言
- 🔋 **省电**：Timer 允许系统合并唤醒，息屏 / 睡眠时暂停轮询
- 🔒 **隐私安全**：全部数据来自本机 SMC / IORegistry，**无网络请求、无权限弹窗、仅在手动导出或记录时保存采样**；无需 root

## 🌡️ 温度映射

默认条左端 = 30°C，右端 = 40°C（均可在设置中调整）：

![五个温度档位](docs/temperature-map.png)

| 温度 | 标准配色 | 色弱友好配色 | 进度 |
|---|---|---|---|
| < 30°C | 翠绿 | 浅蓝 | 只在最左端显示一点（10%） |
| 30 – 36.9°C | 绿色 | 蓝色 | 10% – 70% |
| 37 – 38.9°C | 黄色 | 黄色 | 70% – 89% |
| 39 – 39.9°C | 红色 | 橙色 | 90% – 99% |
| ≥ 40°C | 高饱和紫色 | 朱红 | 占满 + 呼吸闪烁（爆表） |

升温时立即进档；降温时需比阈值低 0.3 °C 才退档。

## 📦 安装

### 下载预编译版本

前往 [Releases](../../releases) 下载最新的 `TemperatureBar-*.zip`（如 `TemperatureBar-0.1.1.zip`），解压后将 `TemperatureBar.app` 拖入 `/Applications` 即可。

> [!NOTE]
> 当前构建为 ad-hoc 签名、未经公证，首次打开会触发 Gatekeeper 提示。任选其一：
>
> - 右键点击 App → **打开** → 再点 **打开**
> - 或在终端执行：`xattr -cr /Applications/TemperatureBar.app`
>
> 预编译版本目前只包含 Apple Silicon（arm64）架构。

### 从源码构建

**运行要求**：macOS 13 及以上（Apple Silicon MacBook 实测通过）。
**编译要求**：推荐 Xcode 26+。`NSGlassEffectView` 已用 `#if compiler(>=6.2)` 隔离，旧版 Xcode 编译时会去掉玻璃效果（未在旧 Xcode 上实测）。

```bash
git clone https://github.com/hajgawh/Temperature-Bar_macOS.git Temperature-Bar
cd Temperature-Bar

make app       # release 构建 + 编译多语言字符串 + 打包 TemperatureBar.app（ad-hoc 签名）
make run       # 构建并启动（会先结束正在运行的实例）
make install   # 安装到 /Applications
make test      # 单元测试
```

### 开发预览与诊断

```bash
make preview                              # 离屏渲染各温度/明暗/配色状态到 /tmp/tempbar-preview/，带像素级断言
.build/debug/TempBarPreview --probe       # 打印本机真实传感器读数（SMC + IORegistry），排查机型兼容性
```

### 修改界面文案

文案集中在 `scripts/gen_xcstrings.py`，改完运行 `make strings` 重新生成 `Support/Localizable.xcstrings`。

## ⚙️ 工作原理

通过 IOKit 打开 `AppleSMC` 用户客户端（只读），按设置的间隔（默认 2 秒）轮询以下传感器键：

- `TB1T` — 电池包 1 温度
- `TB2T` — 电池包 2 温度
- `PSTR` — 整机功耗（System Total，W），不可用时只显示温度曲线

每次采样同时记录时间、两路原始温度、整机功耗，以及 `AppleSmartBattery` 的 `ExternalConnected` 和 `IsCharging`。默认仅在内存中保留最近 30 分钟，退出后清空。切换温度来源会重绘整段历史。睡眠和采样中断处断线，缺失值不按零处理。

SMC 读不到时，退回读取 IORegistry 中的电池温度（`AppleSmartBattery` 的 `Temperature`，或较新机型上 `AppleSmartBatteryPack` → `BatteryData` → `Temperature`，单位 0.01 °C）。

SMC 读取层改写自 [exelban/stats](https://github.com/exelban/stats)（MIT）。除此之外应用不访问任何其他系统服务或网络。

### 曲线和数据导出

两侧纵轴各自缩放。左轴从 0W 起，右轴按所选温度的实测范围取整，只有温度阈值在范围内时才画虚线。

- **导出最近 30 分钟…** 保存点击时的历史快照，即使显示华氏度也导出原始摄氏度。
- **开始连续记录…** 选择文件后从下一次采样起逐行写入，超过 30 分钟仍继续保留。**停止连续记录** 或退出应用后停止写入，之前写入的行会保留。息屏或睡眠暂停采样。再次启动应用不会自动记录。
- CSV 前四列依次为 `timestamp_utc`（UTC 毫秒时间）、`system_total_w`、`tb1t_c`、`tb2t_c`。后三列 `external_connected`、`is_charging`、`segment_start` 用 1 / 0 表示是 / 否。首行和采样中断后的新段以 1 标记。缺失字段留空，不用电池包温度替代两路原始值。

## ❓ 常见问题

**支持哪些机型？**
实测 Apple Silicon MacBook 正常工作（有 TB1T/TB2T 两个键）。没有这些键的机型会自动退回 IORegistry 读数；两者都没有时（虚拟机、台式机等），温度条会显示为空，菜单中显示"不可用"。

**温度条是空的？**
说明当前机型没有对应的 SMC 键，IORegistry 中也没有电池温度，不代表 App 出错。可以运行 `TempBarPreview --probe` 查看具体读数。

**读数准确吗？**
直接读取 SMC 原始传感器值（SP78 类型，分辨率 1/256 °C），与 iStat Menus / Stats 读到的 Battery 1 / Battery 2 一致。开启"平滑读数"后温度条显示的是指数平滑后的值（时间常数约 6 秒），菜单里显示的是原始值。

**能耗如何？**
默认每 2 秒读一次（可改为 1 / 5 / 10 秒），缓存 SMC 键信息，按需读取电池包温度；Timer 允许系统合并唤醒，息屏和睡眠时暂停。

## 🗺️ Roadmap

- [ ] GitHub Actions CI + 自动发布 Release
- [ ] 公证（Notarization），免去 Gatekeeper 提示
- [ ] 通用二进制（arm64 + x86_64）
- [x] 英文界面 / 本地化
- [x] 应用图标
- [ ] 温度超过阈值时发送系统通知
- [ ] 更多传感器可切换（CPU / GPU / 机身）
- [x] °F 单位
- [x] VoiceOver 无障碍支持
- [x] 可配置阈值 / 刷新间隔 / 色弱配色
- [x] 温度历史曲线

## 🏗️ 项目结构

```
Sources/
├── TempBarKit/                 # 可复用库（无 UI 依赖的逻辑都可单测）
│   ├── SMC.swift               # AppleSMC 用户客户端（改写自 Stats，MIT）+ IORegistry 兜底读取
│   ├── SMCDecoder.swift        # SMC / IORegistry 原始字节解码（纯函数）
│   ├── BatteryMonitor.swift    # 温度、整机功耗、供电和充电状态
│   ├── SensorCSV.swift         # 快照导出与连续记录
│   ├── SensorHistory.swift     # 30 分钟原始采样、曲线分段和双轴换算
│   ├── TemperatureScale.swift  # 档位/迟滞/比例、平滑、单位
│   └── TempBarView.swift       # 胶囊温度条视图 + 配色 + Liquid Glass 包装
├── TemperatureBar/             # 正式 App
│   ├── StatusBarController.swift  # NSStatusItem、菜单、轮询、登录项
│   ├── Preferences.swift       # UserDefaults 偏好
│   ├── SettingsView.swift      # SwiftUI 设置窗口
│   └── HistoryChartView.swift  # 菜单内功耗与温度双轴曲线
└── TempBarPreview/             # 离屏渲染验证 + 传感器探测工具（不进 App）
Tests/TempBarKitTests/          # 单元测试
Support/                        # Info.plist、Localizable.xcstrings
scripts/gen_xcstrings.py        # 文案 → 字符串目录生成脚本
```

## 🙏 致谢

- [exelban/stats](https://github.com/exelban/stats)（MIT）— SMC 读取实现与传感器键名参考

## 📄 许可证

[MIT](LICENSE) © Temperature Bar contributors。其中 SMC 读取层改写自 [Stats](https://github.com/exelban/stats)（MIT，© 2019 Serhiy Mytrovtsiy）。
