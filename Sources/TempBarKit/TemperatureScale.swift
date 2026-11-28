import Foundation

/// 温度档位
public enum HeatLevel: Int, CaseIterable, Comparable {
    /// 低于进度条起点
    case cool
    case normal
    case warm
    case hot
    /// 爆表：占满整条并呼吸闪烁
    case critical

    public static func < (lhs: HeatLevel, rhs: HeatLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// 温度 → 档位 / 进度比例的映射规则。纯值类型，便于测试和持久化。
public struct TemperatureScale: Equatable, Codable {
    /// 进度条左端（低于此为 cool）
    public var barMin: Double
    /// 进入 warm（黄色）的温度
    public var warm: Double
    /// 进入 hot（红色）的温度
    public var hot: Double
    /// 进入 critical（爆表）的温度，同时也是进度条右端
    public var critical: Double
    /// 降温退档所需的额外余量，避免读数在阈值附近抖动时来回切换
    public var hysteresis: Double

    public init(barMin: Double = 30, warm: Double = 37, hot: Double = 39, critical: Double = 40, hysteresis: Double = 0.3) {
        self.barMin = barMin
        self.warm = warm
        self.hot = hot
        self.critical = critical
        self.hysteresis = hysteresis
    }

    public static let `default` = TemperatureScale()

    /// 进度条最小可见比例
    public static let minimumFraction = 0.10

    public var isValid: Bool {
        barMin < warm && warm < hot && hot < critical && hysteresis >= 0
    }

    /// 合法的传感器读数范围（排除 0 和明显异常值）
    public static func isPlausible(_ value: Double) -> Bool {
        value.isFinite && value != 0 && value > -30 && value < 120
    }

    /// 不考虑迟滞的档位
    public func rawLevel(for t: Double) -> HeatLevel {
        switch t {
        case ..<barMin: return .cool
        case ..<warm: return .normal
        case ..<hot: return .warm
        case ..<critical: return .hot
        default: return .critical
        }
    }

    /// 带迟滞的档位：升温立即进档；降温需低于阈值 `hysteresis` 才退档
    public func level(for t: Double, previous: HeatLevel?) -> HeatLevel {
        let raw = rawLevel(for: t)
        guard let previous, raw < previous else { return raw }
        let lowered = rawLevel(for: t + hysteresis)
        return Swift.max(raw, Swift.min(previous, lowered))
    }

    /// 进度条填充比例（0.10 ~ 1）
    public func fraction(for t: Double, level: HeatLevel) -> Double {
        switch level {
        case .cool: return Self.minimumFraction
        case .critical: return 1
        default:
            let linear = (t - barMin) / (critical - barMin)
            // 非爆表档最多 99%，保留"占满 = 爆表"的语义
            return Swift.min(0.99, Swift.max(Self.minimumFraction, linear))
        }
    }
}

/// 指数滑动平均，抑制传感器抖动
public struct TemperatureSmoother {
    /// 时间常数（秒）：越大越平滑、越滞后
    public var timeConstant: TimeInterval
    /// 单次变化超过此值时直接跳变（例如切换数据源）
    public var snapThreshold: Double
    public private(set) var value: Double?

    public init(timeConstant: TimeInterval = 6, snapThreshold: Double = 3) {
        self.timeConstant = timeConstant
        self.snapThreshold = snapThreshold
    }

    @discardableResult
    public mutating func add(_ sample: Double?, interval: TimeInterval) -> Double? {
        guard let sample else {
            value = nil
            return nil
        }
        guard let current = value, abs(sample - current) < snapThreshold, timeConstant > 0 else {
            value = sample
            return sample
        }
        let alpha = 1 - exp(-Swift.max(0, interval) / timeConstant)
        let next = current + alpha * (sample - current)
        value = next
        return next
    }

    public mutating func reset() {
        value = nil
    }
}

public struct TemperatureSample: Equatable {
    public let date: Date
    /// 摄氏度
    public let value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// 固定时间窗口的温度历史
public struct TemperatureHistory: Equatable {
    public var window: TimeInterval
    public private(set) var samples: [TemperatureSample] = []

    public init(window: TimeInterval = 30 * 60) {
        self.window = window
    }

    public mutating func append(_ value: Double?, at date: Date = Date()) {
        if let value, TemperatureScale.isPlausible(value) {
            samples.append(TemperatureSample(date: date, value: value))
        }
        prune(now: date)
    }

    public mutating func prune(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-window)
        if let index = samples.firstIndex(where: { $0.date >= cutoff }) {
            if index > 0 { samples.removeFirst(index) }
        } else {
            samples.removeAll()
        }
    }

    public mutating func removeAll() {
        samples.removeAll()
    }

    public var range: ClosedRange<Double>? {
        guard let lo = samples.map(\.value).min(), let hi = samples.map(\.value).max() else { return nil }
        return lo...hi
    }
}

public enum TemperatureUnit: String, CaseIterable, Codable {
    case celsius
    case fahrenheit

    public func convert(fromCelsius c: Double) -> Double {
        switch self {
        case .celsius: return c
        case .fahrenheit: return c * 9 / 5 + 32
        }
    }

    public var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }

    /// 完整格式：`36.8 °C`
    public func format(_ celsius: Double) -> String {
        String(format: "%.1f %@", convert(fromCelsius: celsius), symbol)
    }

    /// 菜单栏紧凑格式：`36.8°`
    public func compactFormat(_ celsius: Double) -> String {
        String(format: "%.1f°", convert(fromCelsius: celsius))
    }
}
