import AppKit
import CoreGraphics
import TempBarKit

// 离屏渲染温度条各状态，输出 PNG 供视觉检查（不进入正式 App）。
// 用真实离屏 NSWindow 走 display()/cacheDisplay 标准捕获路径；
// NSGlassEffectView 需要窗口背景，离屏时走非玻璃降级路径。
//
// `TempBarPreview --probe`：打印本机真实传感器读数（SMC + IORegistry），用于排查机型兼容性。

if CommandLine.arguments.contains("--probe") {
    let reading = BatteryMonitor().readAll(includeRegistry: true)
    func fmt(_ v: Double?) -> String { v.map { String(format: "%.2f °C", $0) } ?? "n/a" }
    print("SMC open:          \(SMC.shared.isOpen)")
    print("TB1T (Battery 1):  \(fmt(reading.battery1))")
    print("TB2T (Battery 2):  \(fmt(reading.battery2))")
    print("IORegistry pack:   \(fmt(reading.pack))")
    print("PSTR (System):     " + (reading.systemWatts.map { String(format: "%.2fW", $0) } ?? "n/a"))
    print("ExternalConnected: " + (reading.externalConnected.map(String.init) ?? "n/a"))
    print("IsCharging:        " + (reading.isCharging.map(String.init) ?? "n/a"))
    exit(0)
}

let dir = "/tmp/tempbar-preview"
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

/// 返回 PNG 数据 + 非背景像素占比（0~1）+ 布局检查结果（nil=未检查），用于程序化断言渲染非空
func render(temp: Double?, label: Bool, dark: Bool, name: String, width: CGFloat? = nil, checkLayout: Bool = false,
            palette: ColorPalette = .standard, unit: TemperatureUnit = .celsius) -> (png: Data, ink: Double, layoutOK: Bool?) {
    var layoutOK: Bool? = nil
    let width: CGFloat = width ?? TempBarView.preferredWidth(showLabel: label)
    let height: CGFloat = 22

    let view = TempBarView(frame: NSRect(x: 0, y: 0, width: width, height: height), useGlass: false)
    view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    view.showLabel = label
    view.palette = palette
    view.unit = unit
    view.temperature = temp

    let bg = dark ? NSColor(white: 0.25, alpha: 1) : NSColor(white: 0.8, alpha: 1)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: width, height: height),
        styleMask: .borderless, backing: .buffered, defer: false
    )
    window.backgroundColor = bg
    window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
    window.contentView?.addSubview(view)
    view.needsLayout = true
    view.layoutSubtreeIfNeeded()
    view.display()

    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        fatalError("no rep for \(name)")
    }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("no png for \(name)")
    }
    window.close()

    // 像素统计：与背景色差异明显的像素占比
    var ink = 0.0
    let total = rep.pixelsWide * rep.pixelsHigh
    if let data = rep.bitmapData {
        let bgRef = bg.usingColorSpace(.deviceRGB)!
        let br = bgRef.redComponent, bgg = bgRef.greenComponent, bb = bgRef.blueComponent
        let ptr = data
        let stride = rep.bytesPerRow
        var hits = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let i = y * stride + x * 4
                let a = Double(ptr[i+3]) / 255
                let r = Double(ptr[i]) / 255, g = Double(ptr[i+1]) / 255, b = Double(ptr[i+2]) / 255
                if a > 0.2, abs(r - br) > 0.12 || a > 0.2 && abs(g - bgg) > 0.12 || a > 0.2 && abs(b - bb) > 0.12 { hits += 1 }
            }
        }
        ink = Double(hits) / Double(total)
    }

    // 布局检查（不在此处退出，保证 PNG 先落盘）：温度文字在左半边，彩色填充在右半边
    if checkLayout, let data = rep.bitmapData {
        let w = rep.pixelsWide, h = rep.pixelsHigh
        let ptr = data
        let stride = rep.bytesPerRow
        var whiteLeft = 0, whiteRight = 0, colorLeft = 0, colorRight = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = y * stride + x * 4
                guard Double(ptr[i+3]) > 128 else { continue }
                let r = Double(ptr[i]) / 255, g = Double(ptr[i+1]) / 255, b = Double(ptr[i+2]) / 255
                let maxC = max(r, g, b), minC = min(r, g, b)
                if r > 0.85, g > 0.85, b > 0.85 {
                    if x < w / 2 { whiteLeft += 1 } else { whiteRight += 1 }
                } else if maxC - minC > 0.25, maxC > 0.4 {
                    if x < w / 2 { colorLeft += 1 } else { colorRight += 1 }
                }
            }
        }
        print("layout(\(name), \(w)x\(h)): white L/R=\(whiteLeft)/\(whiteRight), color L/R=\(colorLeft)/\(colorRight)")
        layoutOK = whiteLeft > whiteRight * 2 && whiteLeft > 20 && colorRight > colorLeft * 2 && colorRight > 20
    }
    return (png, ink, layoutOK)
}

let cases: [(temp: Double?, label: Bool, dark: Bool, name: String, palette: ColorPalette, unit: TemperatureUnit)] = [
    (25.0, false, true, "25-emerald", .standard, .celsius),
    (32.4, false, true, "32.4-green", .standard, .celsius),
    (36.8, true, true, "36.8-green-label", .standard, .celsius),
    (38.5, false, true, "38.5-yellow", .standard, .celsius),
    (39.3, false, true, "39.3-red", .standard, .celsius),
    (40.3, false, true, "40.3-purple", .standard, .celsius),
    (41.5, true, true, "41.5-purple-label", .standard, .celsius),
    (36.8, false, false, "light-36.8-green", .standard, .celsius),
    (38.5, false, true, "cb-38.5-yellow", .colorblind, .celsius),
    (40.3, false, true, "cb-40.3-vermillion", .colorblind, .celsius),
    (40.3, true, true, "fahrenheit-104.5-label", .standard, .fahrenheit),
]

var failed = false
for c in cases {
    let (png, ink, layoutOK) = render(temp: c.temp, label: c.label, dark: c.dark, name: c.name, checkLayout: c.name.contains("label") && !c.name.contains("crushed"),
                                   palette: c.palette, unit: c.unit)
    try? png.write(to: URL(fileURLWithPath: "\(dir)/\(c.name).png"))
    let ok = ink > 0.02 && layoutOK != false
    if !ok { failed = true }
    print("\(ok ? "OK " : "FAIL") \(c.name): ink=\(String(format: "%.1f%%", ink * 100)) layout=\(layoutOK.map { $0 ? "ok" : "BAD" } ?? "-")")
}
if failed {
    print("some renders look empty")
    exit(1)
}

// 无读数状态：不应崩溃，且不应出现彩色填充
let empty = render(temp: nil, label: true, dark: true, name: "unavailable")
try? empty.png.write(to: URL(fileURLWithPath: "\(dir)/unavailable.png"))
print(String(format: "unavailable: ink=%.1f%%", empty.ink * 100))

// 防御检查：64pt 宽度（状态栏项长度没跟上）却开着文字开关时，
// 文字应自动让位，温度条宽度与无文字档一致，不被挤压
let crushed = render(temp: 32.4, label: true, dark: true, name: "crushed-64-label", width: 64)
try? crushed.png.write(to: URL(fileURLWithPath: "\(dir)/crushed-64-label.png"))
let normal = render(temp: 32.4, label: false, dark: true, name: "normal-64", width: 64)
print(String(format: "guard: crushed=%.1f%% normal=%.1f%%", crushed.ink * 100, normal.ink * 100))
if abs(crushed.ink - normal.ink) > 0.015 {
    print("FAIL label guard did not protect bar width")
    exit(1)
}
print("label guard OK")
