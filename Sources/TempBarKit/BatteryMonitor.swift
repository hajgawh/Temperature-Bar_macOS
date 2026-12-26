import Foundation

/// 电池温度数据源：SMC 键 TB1T / TB2T（Apple Silicon 的两个电池包温度传感器），
/// 以 IORegistry `AppleSmartBattery` 的 `Temperature` 作为兜底。
public final class BatteryMonitor {
    public enum Source: String, CaseIterable {
        case battery1
        case battery2
        case max
    }

    public struct Reading: Equatable {
        public var battery1: Double?
        public var battery2: Double?
        /// IORegistry 读数（兜底）
        public var pack: Double?

        /// System Total（PSTR，W）。缺失时保留 nil，不能当作零功耗。
        public var systemWatts: Double?
        /// 分别记录插电与充电，避免把插电但暂停充电当作电池供电。
        public var externalConnected: Bool?
        public var isCharging: Bool?

        public init(battery1: Double? = nil, battery2: Double? = nil, pack: Double? = nil,
                    systemWatts: Double? = nil, externalConnected: Bool? = nil, isCharging: Bool? = nil) {
            self.battery1 = battery1
            self.battery2 = battery2
            self.pack = pack
            self.systemWatts = systemWatts.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            self.externalConnected = externalConnected
            self.isCharging = isCharging
        }

        /// 仅 SMC 读数
        public func smcValue(for source: Source) -> Double? {
            switch source {
            case .battery1: return battery1
            case .battery2: return battery2
            case .max: return [battery1, battery2].compactMap { $0 }.max()
            }
        }

        /// 显示用读数：SMC 不可用时退回 IORegistry
        public func value(for source: Source) -> Double? {
            smcValue(for: source) ?? pack
        }

        public func isUsingFallback(for source: Source) -> Bool {
            smcValue(for: source) == nil && pack != nil
        }

        /// 该数据源在本机是否有独立的 SMC 读数（用于菜单置灰）
        public func isAvailable(_ source: Source) -> Bool {
            switch source {
            case .battery1: return battery1 != nil
            case .battery2: return battery2 != nil
            case .max: return true
            }
        }
    }

    private let smc = SMC.shared
    private let smartBattery = SmartBatteryReader()

    public init() {}

    /// - Parameter includeRegistry: 是否额外读取 IORegistry 电池包温度。SMC 两个键都可用时可以跳过以省电
    ///   （`BatteryData` 字典较大）；任一键缺失时总会读取，保证兜底可用。
    public func readAll(includeRegistry: Bool = true) -> Reading {
        let b1 = sanitize(smc.getValue("TB1T"))
        let b2 = sanitize(smc.getValue("TB2T"))
        let needRegistry = includeRegistry || b1 == nil || b2 == nil
        return Reading(battery1: b1, battery2: b2, pack: needRegistry ? smartBattery.temperature() : nil,
                       systemWatts: smc.getValue("PSTR"),
                       externalConnected: smartBattery.externalConnected, isCharging: smartBattery.isCharging)
    }

    private func sanitize(_ value: Double?) -> Double? {
        guard let value, TemperatureScale.isPlausible(value) else { return nil }
        return value
    }
}
