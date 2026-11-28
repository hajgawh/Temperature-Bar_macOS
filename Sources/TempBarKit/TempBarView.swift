import AppKit

/// 状态栏内容视图：胶囊形底轨 + 彩色进度条 + 可选温度数值
///
/// 颜色规则：
/// - < 30°C   翠绿，进度条只露最左边一点点
/// - 30–36.9°C 绿色
/// - 37–38.9°C 黄色
/// - 39–39.9°C 红色
/// - ≥ 40°C   占满整条，高饱和紫色（脉冲闪烁，表示爆表）
final class TempBarContentView: NSView {
    var temperature: Double? {
        didSet {
            updateFill()
            updateText()
            needsLayout = true
        }
    }

    var showLabel: Bool {
        didSet {
            needsLayout = true
            updateText()
        }
    }

    private let fillLayer = CALayer()
    private let textLayer = CATextLayer()
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)

    init(showLabel: Bool = false) {
        self.showLabel = showLabel
        super.init(frame: NSRect(x: 0, y: 0, width: 64, height: 20))
        wantsLayer = true
        guard let layer = layer else { return }
        layer.masksToBounds = true

        layer.addSublayer(fillLayer)
        textLayer.alignmentMode = .right
        textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        layer.addSublayer(textLayer)

        refreshColors()
        updateFill()
        updateText()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 颜色

    private static let emerald = NSColor(srgbRed: 0.20, green: 0.83, blue: 0.60, alpha: 1) // #34D399
    private static let green = NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1)   // #34C759
    private static let yellow = NSColor(srgbRed: 1.00, green: 0.84, blue: 0.04, alpha: 1)  // #FFD60A
    private static let red = NSColor(srgbRed: 1.00, green: 0.27, blue: 0.23, alpha: 1)     // #FF453A
    private static let purple = NSColor(srgbRed: 0.64, green: 0.12, blue: 0.98, alpha: 1)  // #A31FFA，高饱和爆表紫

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

    private func refreshColors() {
        layer?.backgroundColor = resolvedCGColor(Self.trackColor)
        updateFill()
        updateText()
    }

    // MARK: - 温度 → 比例 / 颜色

    private var fillStyle: (fraction: CGFloat, color: NSColor)? {
        guard let t = temperature, t > 0, t < 120 else { return nil }
        let progress = CGFloat(min(1, max(0.10, (t - 30) / 10)))
        switch t {
        case ..<30: return (0.10, Self.emerald)
        case 30..<37: return (progress, Self.green)
        case 37..<39: return (progress, Self.yellow)
        case 39..<40: return (progress, Self.red)
        default: return (1, Self.purple)
        }
    }

    private func updateFill() {
        if let style = fillStyle {
            fillLayer.isHidden = false
            fillLayer.backgroundColor = resolvedCGColor(style.color)
        } else {
            fillLayer.isHidden = true
        }
    }

    private func updateText() {
        guard let t = temperature else {
            textLayer.string = nil
            return
        }
        textLayer.string = String(format: "%.1f°", t)
        textLayer.font = font
        textLayer.fontSize = 11
        textLayer.foregroundColor = resolvedCGColor(Self.textColor)
    }

    /// ≥40°C 时进度条缓慢呼吸闪烁
    private func updatePulse() {
        let overheat = temperature.map { $0 >= 40 } ?? false
        if overheat, fillLayer.animation(forKey: "pulse") == nil {
            let anim = CABasicAnimation(keyPath: "opacity")
            anim.fromValue = 1.0
            anim.toValue = 0.55
            anim.duration = 0.8
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            fillLayer.add(anim, forKey: "pulse")
        } else if !overheat {
            fillLayer.removeAnimation(forKey: "pulse")
        }
    }

    // MARK: - 布局

    override func layout() {
        super.layout()
        guard let layer = layer, bounds.width > 1, bounds.height > 1 else { return }
        layer.cornerRadius = bounds.height / 2

        let inset: CGFloat = 3
        // 空间不足以同时容纳条和文字时，放弃文字，保证温度条完整（条至少 40pt）
        let barRect = bounds.insetBy(dx: inset + 1, dy: inset)
        let labelVisible = showLabel && barRect.width - 36 - 4 >= 40
        let labelWidth: CGFloat = labelVisible ? 36 : 0
        let gap: CGFloat = labelVisible ? 4 : 0
        let barWidth = max(1, barRect.width - labelWidth - gap)
        let barHeight = min(barRect.height, 11)

        if let style = fillStyle {
            let fillWidth = min(barWidth, max(8, barWidth * style.fraction))
            fillLayer.frame = NSRect(x: barRect.minX + labelWidth + gap,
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
            textLayer.frame = NSRect(x: barRect.minX,
                                     y: (bounds.height - textHeight) / 2,
                                     width: labelWidth,
                                     height: textHeight)
        } else {
            textLayer.isHidden = true
        }

        updatePulse()
    }
}

/// 状态栏整体控件：macOS 26+ 用 NSGlassEffectView 包一层液态玻璃，旧系统退化为半透明胶囊
public final class TempBarView: NSView {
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

    public init(frame: NSRect, useGlass: Bool = true) {
        super.init(frame: frame)
        wantsLayer = true

        if useGlass, #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.contentView = content
            addSubview(glass)
            glassView = glass
        } else {
            addSubview(content)
        }
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layout() {
        super.layout()
        let inset = max(2, bounds.height * 0.13)
        let pill = bounds.insetBy(dx: 0.5, dy: inset)
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            glass.frame = pill
            glass.cornerRadius = pill.height / 2
            content.frame = glass.bounds
        } else {
            content.frame = pill
        }
    }
}
