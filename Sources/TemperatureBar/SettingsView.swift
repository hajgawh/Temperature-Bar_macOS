import AppKit
import SwiftUI
import TempBarKit

struct SettingsView: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                Picker("数据源", selection: $prefs.source) {
                    ForEach(BatteryMonitor.Source.allCases, id: \.self) { source in
                        Text(source.localizedTitle).tag(source)
                    }
                }
                Picker("刷新间隔", selection: $prefs.pollInterval) {
                    ForEach(Preferences.pollIntervalChoices, id: \.self) { seconds in
                        Text("\(Int(seconds)) 秒").tag(seconds)
                    }
                }
                Toggle("平滑读数", isOn: $prefs.smoothing)
            } header: {
                Text("通用")
            }

            Section {
                Picker("温度单位", selection: $prefs.unit) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { unit in
                        Text(unit.localizedTitle).tag(unit)
                    }
                }
                Picker("配色方案", selection: $prefs.palette) {
                    ForEach(ColorPalette.allCases, id: \.self) { palette in
                        Text(palette.localizedTitle).tag(palette)
                    }
                }
                PalettePreview(palette: prefs.palette)
                Toggle("显示温度数值", isOn: $prefs.showLabel)
            } header: {
                Text("外观")
            }

            Section {
                thresholdStepper("进度条起点", value: $prefs.scale.barMin,
                                 lower: 15, upper: prefs.scale.warm - 0.5)
                thresholdStepper("偏热起点", value: $prefs.scale.warm,
                                 lower: prefs.scale.barMin + 0.5, upper: prefs.scale.hot - 0.5)
                thresholdStepper("过热起点", value: $prefs.scale.hot,
                                 lower: prefs.scale.warm + 0.5, upper: prefs.scale.critical - 0.5)
                thresholdStepper("爆表（占满）", value: $prefs.scale.critical,
                                 lower: prefs.scale.hot + 0.5, upper: 60)
                HStack {
                    Spacer()
                    Button("恢复默认") { prefs.resetScale() }
                        .disabled(prefs.scale == .default)
                }
            } header: {
                Text("温度阈值（°C）")
            } footer: {
                Text("降温时需比阈值低 0.3 °C 才会退档，避免在边界来回闪烁。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 范围由相邻阈值决定；即使存储值异常导致上下界交叉，也不让 ClosedRange 崩溃
    private func thresholdStepper(_ title: LocalizedStringKey, value: Binding<Double>, lower: Double, upper: Double) -> some View {
        Stepper(value: value, in: lower...max(lower, upper), step: 0.5) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: String(format: "%.1f", value.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 五个档位的色块预览
private struct PalettePreview: View {
    let palette: ColorPalette

    var body: some View {
        HStack(spacing: 6) {
            ForEach(HeatLevel.allCases, id: \.self) { level in
                Capsule()
                    .fill(Color(nsColor: palette.color(for: level)))
                    .frame(height: 8)
            }
        }
        .accessibilityHidden(true)
    }
}

final class SettingsWindowController: NSWindowController {
    convenience init(prefs: Preferences) {
        let hosting = NSHostingController(rootView: SettingsView(prefs: prefs))
        let window = NSWindow(contentViewController: hosting)
        window.title = String(localized: "Temperature Bar 设置")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        self.init(window: window)
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
