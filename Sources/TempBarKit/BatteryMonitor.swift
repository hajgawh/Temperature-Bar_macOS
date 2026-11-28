import Foundation

/// 电池温度数据源：SMC 键 TB1T / TB2T（Apple Silicon 的两个电池包温度传感器）
public final class BatteryMonitor {
    public enum Source: String, CaseIterable {
        case battery1
        case battery2
        case max

        public var title: String {
            switch self {
            case .battery1: return "显示 Battery 1"
            case .battery2: return "显示 Battery 2"
            case .max: return "两者取最大值"
            }
        }
    }

    public struct Reading {
        public let battery1: Double?
        public let battery2: Double?

        public func value(for source: Source) -> Double? {
            switch source {
            case .battery1: return battery1
            case .battery2: return battery2
            case .max: return [battery1, battery2].compactMap { $0 }.max()
            }
        }
    }

    private let smc = SMC.shared

    public init() {}

    public func readAll() -> Reading {
        Reading(battery1: sanitize(smc.getValue("TB1T")),
                battery2: sanitize(smc.getValue("TB2T")))
    }

    /// 过滤明显异常的读数（键不存在/读取失败时 SMC 返回 nil）
    private func sanitize(_ value: Double?) -> Double? {
        guard let value, value > 0, value < 120 else { return nil }
        return value
    }
}
