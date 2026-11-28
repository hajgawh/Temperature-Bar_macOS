import AppKit

/// 配色方案
public enum ColorPalette: String, CaseIterable, Codable {
    /// 绿 → 黄 → 红 → 紫
    case standard
    /// Okabe–Ito 色板：浅蓝 → 蓝 → 黄 → 橙 → 朱红，红绿色弱可区分
    case colorblind

    public func color(for level: HeatLevel) -> NSColor {
        switch self {
        case .standard:
            switch level {
            case .cool: return NSColor(srgbRed: 0.20, green: 0.83, blue: 0.60, alpha: 1)     // #34D399
            case .normal: return NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1)   // #34C759
            case .warm: return NSColor(srgbRed: 1.00, green: 0.84, blue: 0.04, alpha: 1)     // #FFD60A
            case .hot: return NSColor(srgbRed: 1.00, green: 0.27, blue: 0.23, alpha: 1)      // #FF453A
            case .critical: return NSColor(srgbRed: 0.64, green: 0.12, blue: 0.98, alpha: 1) // #A31FFA
            }
        case .colorblind:
            switch level {
            case .cool: return NSColor(srgbRed: 0.34, green: 0.71, blue: 0.91, alpha: 1)     // #56B4E9
            case .normal: return NSColor(srgbRed: 0.00, green: 0.45, blue: 0.70, alpha: 1)   // #0072B2
            case .warm: return NSColor(srgbRed: 0.94, green: 0.89, blue: 0.26, alpha: 1)     // #F0E442
            case .hot: return NSColor(srgbRed: 0.90, green: 0.62, blue: 0.00, alpha: 1)      // #E69F00
            case .critical: return NSColor(srgbRed: 0.84, green: 0.37, blue: 0.00, alpha: 1) // #D55E00
            }
        }
    }
}

/// 状态栏内容视图：胶囊形底轨 + 彩色进度条 + 可选温度数值
///
/// 档位、比例由 `TemperatureScale` 决定（带迟滞），颜色由 `ColorPalette` 决定。
/// 爆表档在未开启"减弱动态效果"时缓慢呼吸闪烁。
final class TempBarContentView: NSView {
    var temperature: Double? {
        didSet {
            guard temperature != oldValue else { return }
            stateDidChange()
        }
    }

    var showLabel: Bool {
        didSet {
            guard showLabel != oldValue else { return }
            needsLayout = true
            updateText()
        }
    }

    var scale: TemperatureScale = .default {
        didSet {
            guard scale != oldValue else { return }
            level = nil
            stateDidChange()
        }
    }

    var palette: ColorPalette = .standard {
        didSet { updateFill() }
    }

    var unit: TemperatureUnit = .celsius {
        didSet { updateText() }
    }

    private(set) var level: HeatLevel?

    private let fillLayer = CALayer()
    private let textLayer = CATextLayer()
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)

    init(showLabel: Bool = false) {
        self.showLabel = showLabel
        super.init(frame: NSRect(x: 0, y: 0, width: 64, height: 20))
        wantsLayer = true
        guard let layer = layer else { return }
        layer.masksToBounds = true

        // 关闭隐式动画：frame / 颜色变化立即生效，行为可预期
        let noActions: [String: CAAction] = ["bounds": NSNull(), "position": NSNull(),
                                             "frame": NSNull(), "backgroundColor": NSNull(),
                                             "contents": NSNull(), "hidden": NSNull()]
        fillLayer.actions = noActions
        textLayer.actions = noActions

        layer.addSublayer(fillLayer)
        textLayer.alignmentMode = .left
        textLayer.font = font
        textLayer.fontSize = 11
        textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        layer.addSublayer(textLayer)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(accessibilityOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)

        refreshColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func stateDidChange() {
        if let t = temperature, TemperatureScale.isPlausible(t), scale.isValid {
            level = scale.level(for: t, previous: level)
        } else {
            level = nil
        }
        updateFill()
        updateText()
        updatePulse()
        needsLayout = true
    }

    // MARK: - 颜色

    private static let trackColor = NSColor(name: nil) { appearance in
        isDark(appearance) ? NSColor.white.withAlphaComponent(0.17) : NSColor.black.withAlphaComponent(0.10)
    }
    private static let textColor = NSColor(name: nil) { appearance in
        isDark(appearance) ? NSColor.white.withAlphaComponent(0.95) : NSColor.black.withAlphaComponent(0.80)
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        guard let best = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]) else {
            return false
        }
        return best == .darkAqua || best == .vibrantDark
    }

    /// 在视图当前外观下解析动态颜色为 CGColor
    private func resolvedCGColor(_ color: NSColor) -> CGColor {
        var cg = NSColor.clear.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { cg = color.cgColor }
        return cg
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    /// 在不同缩放比例的显示器间移动时更新文字渲染分辨率，避免发虚
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        textLayer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private func refreshColors() {
        layer?.backgroundColor = resolvedCGColor(Self.trackColor)
        updateFill()
        updateText()
    }

    private func updateFill() {
        if let level {
            fillLayer.isHidden = false
            fillLayer.backgroundColor = resolvedCGColor(palette.color(for: level))
        } else {
            fillLayer.isHidden = true
        }
    }

    private func updateText() {
        guard let t = temperature, TemperatureScale.isPlausible(t) else {
            textLayer.string = nil
            return
        }
        textLayer.string = unit.compactFormat(t)
        textLayer.foregroundColor = resolvedCGColor(Self.textColor)
    }

    // MARK: - 呼吸动画

    @objc private func accessibilityOptionsChanged() {
        fillLayer.removeAnimation(forKey: "pulse")
        updatePulse()
    }

    /// 爆表时进度条缓慢呼吸闪烁；尊重系统"减弱动态效果"
    private func updatePulse() {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let shouldPulse = level == .critical && !reduceMotion
        if shouldPulse, fillLayer.animation(forKey: "pulse") == nil {
            let anim = CABasicAnimation(keyPath: "opacity")
            anim.fromValue = 1.0
            anim.toValue = 0.55
            anim.duration = 0.8
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            fillLayer.add(anim, forKey: "pulse")
        } else if !shouldPulse {
            fillLayer.removeAnimation(forKey: "pulse")
        }
    }

    // MARK: - 布局

    override func layout() {
        super.layout()
        guard let layer = layer, bounds.width > 1, bounds.height > 1 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        layer.cornerRadius = bounds.height / 2

        let inset: CGFloat = 3
        // 空间不足以同时容纳条和文字时，放弃文字，保证温度条完整（条至少 40pt）
        let barRect = bounds.insetBy(dx: inset + 1, dy: inset)
        let measuredLabelWidth: CGFloat = (textLayer.string as? String).map {
            ceil(($0 as NSString).size(withAttributes: [.font: font]).width)
        } ?? 0
        // 胶囊左右端是半圆弧（半径 ≈ 8pt），文字额外向右让出 4pt 避免贴边
        let textLeadingInset: CGFloat = 4
        let labelSlotWidth = textLeadingInset + measuredLabelWidth
        let labelVisible = showLabel && measuredLabelWidth > 0 && barRect.width - labelSlotWidth - 4 >= 40
        let occupiedLabelWidth: CGFloat = labelVisible ? labelSlotWidth : 0
        let gap: CGFloat = labelVisible ? 4 : 0
        let barWidth = max(1, barRect.width - occupiedLabelWidth - gap)
        let barHeight = min(barRect.height, 11)

        if let level, let t = temperature {
            let fraction = CGFloat(scale.fraction(for: t, level: level))
            let fillWidth = min(barWidth, max(8, barWidth * fraction))
            fillLayer.frame = NSRect(x: barRect.minX + occupiedLabelWidth + gap,
                                     y: bounds.midY - barHeight / 2,
                                     width: fillWidth,
                                     height: barHeight)
            fillLayer.cornerRadius = barHeight / 2
            fillLayer.isHidden = false
        } else {
            fillLayer.isHidden = true
        }

        if labelVisible {
            textLayer.isHidden = false
            let textHeight: CGFloat = 14
            textLayer.frame = NSRect(x: barRect.minX + textLeadingInset,
                                     y: (bounds.height - textHeight) / 2,
                                     width: measuredLabelWidth,
                                     height: textHeight)
        } else {
            textLayer.isHidden = true
        }
    }
}

/// 状态栏整体控件：macOS 26+ 用 NSGlassEffectView 包一层液态玻璃，旧系统退化为半透明胶囊
public final class TempBarView: NSView {
    /// 状态栏项宽度：仅温度条 / 温度条 + 数值
    public static let compactWidth: CGFloat = 64
    public static let labeledWidth: CGFloat = 106

    public static func preferredWidth(showLabel: Bool) -> CGFloat {
        showLabel ? labeledWidth : compactWidth
    }

    private let content = TempBarContentView()
    private var glassView: NSView?

    public var temperature: Double? {
        get { content.temperature }
        set { content.temperature = newValue }
    }

    public var showLabel: Bool {
        get { content.showLabel }
        set { content.showLabel = newValue }
    }

    public var scale: TemperatureScale {
        get { content.scale }
        set { content.scale = newValue }
    }

    public var palette: ColorPalette {
        get { content.palette }
        set { content.palette = newValue }
    }

    public var unit: TemperatureUnit {
        get { content.unit }
        set { content.unit = newValue }
    }

    /// 当前档位（带迟滞），无读数时为 nil
    public var level: HeatLevel? { content.level }

    public init(frame: NSRect, useGlass: Bool = true) {
        super.init(frame: frame)
        wantsLayer = true

        #if compiler(>=6.2)
        if useGlass, #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.contentView = content
            addSubview(glass)
            glassView = glass
            return
        }
        #endif
        addSubview(content)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layout() {
        super.layout()
        let inset = max(2, bounds.height * 0.13)
        let pill = bounds.insetBy(dx: 0.5, dy: inset)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            glass.frame = pill
            glass.cornerRadius = pill.height / 2
            content.frame = glass.bounds
            return
        }
        #endif
        content.frame = pill
    }
}
