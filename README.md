<div align="center">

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

- 🌡️ **一眼读温度**：胶囊进度条 + 分级配色，≥ 40°C 时呼吸闪烁警告
- 🔢 **可选数值**：在条旁显示温度数值（如 `36.8°`）
- 🔋 **双电芯可选**：读取 Apple Silicon 的两个电池温度传感器（TB1T / TB2T），可切换显示 Battery 1 / Battery 2 / 两者取最大值
- 🪟 **Liquid Glass**：macOS 26+ 自动使用系统玻璃材质（`NSGlassEffectView`），旧系统降级为半透明胶囊
- 🚀 **登录自启**：基于 `SMAppService`，菜单里一键开关
- 🔒 **隐私安全**：全部数据来自本机 SMC，**无网络请求、无权限弹窗、不收集任何数据**；无需 root

## 🌡️ 温度映射

条左端 = 30°C，右端 = 40°C：

![五个温度档位](docs/temperature-map.png)

| 温度 | 颜色 | 进度 |
|---|---|---|
| < 30°C | 翠绿 | 只在最左端显示一点（10%） |
| 30 – 36.9°C | 绿色 | 10% – 70% |
| 37 – 38.9°C | 黄色 | 70% – 89% |
| 39 – 39.9°C | 红色 | 90% – 99% |
| ≥ 40°C | 高饱和紫色 | 占满 + 呼吸闪烁（爆表） |

## 📦 安装

### 下载预编译版本

前往 [Releases](../../releases) 下载 `TemperatureBar.app`，拖入 `/Applications` 即可。

> [!NOTE]
> 当前构建为 ad-hoc 签名、未经公证，首次打开会触发 Gatekeeper 提示。任选其一：
>
> - 右键点击 App → **打开** → 再点 **打开**
> - 或在终端执行：`xattr -cr /Applications/TemperatureBar.app`

### 从源码构建

**运行要求**：macOS 13 及以上（Apple Silicon MacBook 实测通过）。
**编译要求**：Xcode 26+（代码引用了 macOS 26 SDK 的 `NSGlassEffectView`，旧 SDK 编译会失败）。

```bash
git clone <本仓库地址> Temperature-Bar
cd Temperature-Bar

make app       # release 构建 + 打包 TemperatureBar.app（ad-hoc 签名）
make run       # 构建并启动
make install   # 安装到 /Applications
```

### 开发预览

离屏渲染 8 种温度/明暗状态到 `/tmp/tempbar-preview/`，并带像素级断言（渲染非空、文字与色条布局、挤压保护）：

```bash
swift build && .build/debug/TempBarPreview
```

## ⚙️ 工作原理

通过 IOKit 打开 `AppleSMC` 用户客户端（只读），每 2 秒轮询一次电池温度传感器键：

- `TB1T` — 电池包 1 温度
- `TB2T` — 电池包 2 温度

SMC 读取层改写自 [exelban/stats](https://github.com/exelban/stats)（MIT）。除此之外应用不访问任何其他系统服务或网络。

## ❓ 常见问题

**支持哪些机型？**
实测 Apple Silicon MacBook 正常工作（有 TB1T/TB2T 两个键）；部分 Intel 机型的电池温度键为 TB1T，同样可读。没有这些键的机型（虚拟机、台式机等）温度条会显示为空，菜单中显示"不可用"。

**温度条是空的？**
说明当前机型没有对应的 SMC 键或读取失败，不代表 App 出错。

**读数准确吗？**
直接读取 SMC 原始传感器值（SP78 类型，精度 ±0.25°C 左右），与 iStat Menus / Stats 读到的 Battery 1 / Battery 2 一致。

**为什么 2 秒轮询一次？**
电池温度变化缓慢，2 秒足够跟手。如果你在意能耗，欢迎提 PR 把间隔做成可配置。

## 🗺️ Roadmap

- [ ] GitHub Actions CI + 自动发布 Release
- [ ] 公证（Notarization），免去 Gatekeeper 提示
- [ ] 英文界面 / 本地化
- [ ] 应用图标
- [ ] 温度超过阈值时发送系统通知
- [ ] 更多传感器可切换（CPU / GPU / 机身）
- [ ] °F 单位
- [ ] VoiceOver 无障碍支持

## 🏗️ 项目结构

```
Sources/
├── TempBarKit/            # 可复用库
│   ├── SMC.swift          # AppleSMC 用户客户端（改写自 Stats，MIT）
│   ├── BatteryMonitor.swift   # TB1T/TB2T 读取与数据源选择
│   └── TempBarView.swift  # 胶囊温度条视图 + Liquid Glass 包装
├── TemperatureBar/        # 正式 App（NSStatusItem + 菜单）
└── TempBarPreview/        # 离屏渲染验证工具（不进 App）
```

## 🙏 致谢

- [exelban/stats](https://github.com/exelban/stats)（MIT）— SMC 读取实现与传感器键名参考

## 📄 许可证

[MIT](LICENSE) © Temperature Bar contributors。其中 SMC 读取层改写自 [Stats](https://github.com/exelban/stats)（MIT，© 2019 Serhiy Mytrovtsiy）。
