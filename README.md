# Temperature Bar

macOS 状态栏电池温度条。通过 SMC 读取 Apple Silicon MacBook 的两个电池温度传感器（TB1T / TB2T，即 Stats 里的 Battery 1 / Battery 2），以胶囊形进度条显示在菜单栏。

## 温度映射

条左端 = 30°C，右端 = 40°C：

| 温度 | 颜色 | 进度 |
|---|---|---|
| < 30°C | 翠绿 | 只在最左端显示一点（10%） |
| 30 – 36.9°C | 绿色 | 10% – 70% |
| 37 – 38.9°C | 黄色 | 70% – 89% |
| 39 – 39.9°C | 红色 | 90% – 99% |
| ≥ 40°C | 高饱和紫色 | 占满 + 呼吸闪烁（爆表） |

## 功能

- 数据源可选：Battery 1 / Battery 2 / 两者取最大（菜单切换，默认取最大）
- 可选显示温度数值（如 `36.8°`）
- macOS 26+ 自动使用系统 Liquid Glass 材质（`NSGlassEffectView`），旧系统降级为半透明胶囊
- 登录自启（SMAppService）
- 无需 root、无需任何系统权限，2 秒轮询一次 SMC

## 构建与运行

```bash
make app    # debug 构建 + 打包 TemperatureBar.app（ad-hoc 签名）
make run    # 构建并启动
make install  # 安装到 /Applications
```

开发预览（离屏渲染 7 种温度状态到 /tmp/tempbar-preview，带像素断言）：

```bash
swift build && .build/debug/TempBarPreview
```

## 结构

```
Sources/
├── TempBarKit/            # 可复用库
│   ├── SMC.swift          # AppleSMC 用户客户端（改写自 Stats，MIT）
│   ├── BatteryMonitor.swift   # TB1T/TB2T 读取与数据源选择
│   └── TempBarView.swift  # 胶囊温度条视图 + Liquid Glass 包装
├── TemperatureBar/        # 正式 App（NSStatusItem + 菜单）
└── TempBarPreview/        # 离屏渲染验证工具（不进 App）
```

## 已知限制

- 仅支持带上述 SMC 键的机型（Apple Silicon MacBook 实测通过；Intel Mac 的电池温度键为 TB1T，同样可读）
- ≥ 40°C 后进度条占满并以高饱和紫色呼吸闪烁提示爆表（按设计）

## 致谢

- [exelban/stats](https://github.com/exelban/stats)（MIT）— SMC 读取实现与传感器键名参考
