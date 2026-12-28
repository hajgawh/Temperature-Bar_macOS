<div align="center">

[中文](README.md) | **English**

# Temperature Bar

**Your MacBook's battery temperature, live in the macOS menu bar — as a color-coded pill**

![Temperature Bar screenshot](docs/hero.png)

![Platform](https://img.shields.io/badge/macOS-13%2B-black?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-blue.svg)

[Features](#-features) · [Temperature scale](#-temperature-scale) · [Install](#-install) · [How it works](#-how-it-works) · [Roadmap](#-roadmap)

</div>

---

## ✨ Features

- 🌡️ **Temperature at a glance**: pill progress bar with graded colors, plus a breathing-pulse warning when it maxes out (animation is disabled automatically when Reduce Motion is on)
- 🧲 **No boundary flicker**: 0.3 °C hysteresis between tiers and exponential smoothing on readings — values jittering around 39.9/40.0 won't flip back and forth between red and purple
- 🔢 **Optional numeric readout**: show the value next to the bar (e.g. `36.8°`), °C / °F supported
- 📈 **Mini chart**: system power (left axis, W) and selected battery temperature (right axis, °C / °F) over the last 30 minutes, with current power and charging status
- 🔋 **Per-cell choice**: reads both battery temperature sensors on Apple Silicon (TB1T / TB2T); switch between Battery 1 / Battery 2 / the higher of the two; sensors your machine doesn't have are greyed out automatically
- 🛟 **Automatic fallback**: when SMC is unavailable, falls back to the battery temperature from IORegistry (public API)
- 🎨 **Configurable**: settings window (⌘,) for refresh interval, temperature thresholds, units, and color scheme (including a color-blind friendly palette)
- 🪟 **Liquid Glass**: uses the system glass material on macOS 26+ (`NSGlassEffectView`), degrades to a translucent pill on older systems
- 🚀 **Launch at login**: based on `SMAppService`, guides you to System Settings when approval is needed
- ♿ **Accessible**: VoiceOver reads the current temperature and sensor details
- 🌐 **Bilingual**: English and Simplified Chinese, follows the system language
- 🔋 **Energy-friendly**: the timer tolerates coalesced wakeups; polling pauses while the display is off or the Mac is asleep
- 🔒 **Privacy-safe**: all data comes from the local SMC / IORegistry — **no network requests, no permission prompts, no automatic sensor logs**; no root required

## 🌡️ Temperature scale

By default the bar spans 30 °C (left end) to 40 °C (right end), both adjustable in Settings:

![Five temperature tiers](docs/temperature-map.png)

| Temperature | Standard palette | Color-blind friendly | Progress |
|---|---|---|---|
| < 30 °C | Emerald | Light blue | a sliver at the far left (10%) |
| 30 – 36.9 °C | Green | Blue | 10% – 70% |
| 37 – 38.9 °C | Yellow | Yellow | 70% – 89% |
| 39 – 39.9 °C | Red | Orange | 90% – 99% |
| ≥ 40 °C | Saturated purple | Vermilion | full bar + breathing pulse (maxed out) |

Heating crosses a tier immediately; cooling must drop 0.3 °C below the threshold before stepping back down.

## 📦 Install

### Download a prebuilt copy

Download the latest `TemperatureBar-*.zip` (e.g. `TemperatureBar-0.2.0.zip`) from [Releases](../../releases), unzip it, and drag `TemperatureBar.app` into `/Applications`.

> [!NOTE]
> Builds are ad-hoc signed and not notarized, so Gatekeeper will warn on first launch. Either:
>
> - Right-click the app → **Open** → click **Open** again, or
> - Run in Terminal: `xattr -cr /Applications/TemperatureBar.app`
>
> Prebuilt binaries are currently Apple Silicon (arm64) only.

### Build from source

**Runtime**: macOS 13 or later (tested on Apple Silicon MacBooks).
**Building**: Xcode 26+ recommended. `NSGlassEffectView` is wrapped in `#if compiler(>=6.2)`, so older Xcode versions build fine — just without the glass effect (untested on older Xcode).

```bash
git clone https://github.com/hajgawh/Temperature-Bar_macOS.git Temperature-Bar
cd Temperature-Bar

make app       # release build + localized strings + bundle TemperatureBar.app (ad-hoc signed)
make run       # build and launch (kills a running instance first)
make install   # install to /Applications
make test      # unit tests
```

### Preview & diagnostics

```bash
make preview                              # offscreen-render every temperature/light/palette state to /tmp/tempbar-preview/, with pixel-level assertions
.build/debug/TempBarPreview --probe       # print this machine's real sensor readings (SMC + IORegistry) to debug hardware compatibility
```

### Editing UI strings

All UI strings live in `scripts/gen_xcstrings.py`; run `make strings` after editing to regenerate `Support/Localizable.xcstrings`.

## ⚙️ How it works

The app opens the `AppleSMC` user client via IOKit (read-only) and polls the following sensor keys at the configured interval (2 s by default):

- `TB1T` — battery pack 1 temperature
- `TB2T` — battery pack 2 temperature
- `PSTR` — System Total power (W). The temperature chart still works if power is unavailable.

Each sample includes the timestamp, both raw temperatures, system power and the `ExternalConnected` and `IsCharging` flags from `AppleSmartBattery`. By default the app keeps 30 minutes of history in memory and clears it on quit. Switching temperature sources redraws the full history. Sleep and missing samples leave gaps in the lines.

If SMC is unavailable, it falls back to the battery temperature in IORegistry (`Temperature` under `AppleSmartBattery`, or on newer models `AppleSmartBatteryPack` → `BatteryData` → `Temperature`, in 0.01 °C units).

The SMC layer is adapted from [exelban/stats](https://github.com/exelban/stats) (MIT). Beyond that, the app touches no other system services and makes no network requests.

### Chart and CSV export

The axes scale independently. The left axis starts at 0W. Only measured temperatures set the right axis range. The dashed threshold appears when it falls within that range.

- **Export Last 30 Minutes…** saves a snapshot of the current history.
- **Start Continuous Recording…** writes each new sample to a local CSV until you select **Stop Continuous Recording** or quit. The file retains samples beyond the 30-minute chart window. Sampling pauses during display and system sleep. Recording does not restart automatically.
- Each row includes a UTC timestamp with milliseconds, System Total in watts, both raw temperatures in °C, external power and charging flags, and a segment start flag. Flags use 1 or 0. The first row and the first sample after a break start a segment. Missing fields stay empty.

## ❓ FAQ

**Which machines are supported?**
Tested working on Apple Silicon MacBooks (they expose TB1T/TB2T). Machines without those keys automatically fall back to IORegistry; if neither source is available (VMs, desktops, etc.), the bar stays empty and the menu shows "Unavailable".

**Why is the bar empty?**
Your machine has neither the matching SMC keys nor an IORegistry battery temperature — not a bug. Run `TempBarPreview --probe` to see the raw readings.

**How accurate is it?**
It reads raw SMC sensor values (SP78 type, 1/256 °C resolution) — the same "Battery 1 / Battery 2" values iStat Menus or Stats show. With "smooth readings" enabled, the bar shows the exponentially smoothed value (~6 s time constant) while the menu shows the raw value.

**What about energy use?**
It reads once every 2 s by default (1 / 5 / 10 s selectable), and caches SMC key info. The timer allows coalesced wakeups and pauses during display sleep and system sleep.

## 🗺️ Roadmap

- [ ] GitHub Actions CI + automated releases
- [ ] Notarization (no more Gatekeeper warnings)
- [ ] Universal binary (arm64 + x86_64)
- [x] English UI / localization
- [x] App icon
- [ ] System notifications when a temperature threshold is crossed
- [ ] More sensors to choose from (CPU / GPU / enclosure)
- [x] °F support
- [x] VoiceOver support
- [x] Configurable thresholds / refresh interval / color-blind palette
- [x] Temperature history chart

## 🏗️ Project structure

```
Sources/
├── TempBarKit/                 # Reusable library (UI-free logic is unit-testable)
│   ├── SMC.swift               # AppleSMC user client (adapted from Stats, MIT) + IORegistry fallback
│   ├── SMCDecoder.swift        # Raw SMC / IORegistry byte decoding (pure functions)
│   ├── BatteryMonitor.swift    # Temperature, system power and charging state
│   ├── SensorCSV.swift         # Snapshot export and continuous recording
│   ├── SensorHistory.swift     # Rolling samples, line segments and axis scaling
│   ├── TemperatureScale.swift  # Tiers/hysteresis/fraction, smoothing, units
│   └── TempBarView.swift       # Pill temperature bar view + palettes + Liquid Glass wrapper
├── TemperatureBar/             # The app itself
│   ├── StatusBarController.swift  # NSStatusItem, menu, polling, login item
│   ├── Preferences.swift       # UserDefaults-backed preferences
│   ├── SettingsView.swift      # SwiftUI settings window
│   └── HistoryChartView.swift  # Dual-axis power and temperature chart
└── TempBarPreview/             # Offscreen render tests + sensor probe tool (not shipped in the app)
Tests/TempBarKitTests/          # Unit tests
Support/                        # Info.plist, Localizable.xcstrings
scripts/gen_xcstrings.py        # String catalog generation script
```

## 🙏 Acknowledgments

- [exelban/stats](https://github.com/exelban/stats) (MIT) — SMC read implementation and sensor key reference

## 📄 License

[MIT](LICENSE) © Temperature Bar contributors. The SMC layer is adapted from [Stats](https://github.com/exelban/stats) (MIT, © 2019 Serhiy Mytrovtsiy).
