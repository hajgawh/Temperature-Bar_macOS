import Combine
import Foundation
import TempBarKit

/// 用户偏好，持久化到 UserDefaults；SwiftUI 设置界面和状态栏控制器共享同一实例
final class Preferences: ObservableObject {
    static let pollIntervalChoices: [Double] = [1, 2, 5, 10]

    private let defaults: UserDefaults

    private enum Key {
        static let source = "source"
        static let showLabel = "showLabel"
        static let pollInterval = "pollInterval"
        static let unit = "unit"
        static let palette = "palette"
        static let smoothing = "smoothing"
        static let scale = "temperatureScale"
    }

    @Published var source: BatteryMonitor.Source {
        didSet { defaults.set(source.rawValue, forKey: Key.source) }
    }

    @Published var showLabel: Bool {
        didSet { defaults.set(showLabel, forKey: Key.showLabel) }
    }

    @Published var pollInterval: Double {
        didSet { defaults.set(pollInterval, forKey: Key.pollInterval) }
    }

    @Published var unit: TemperatureUnit {
        didSet { defaults.set(unit.rawValue, forKey: Key.unit) }
    }

    @Published var palette: ColorPalette {
        didSet { defaults.set(palette.rawValue, forKey: Key.palette) }
    }

    @Published var smoothing: Bool {
        didSet { defaults.set(smoothing, forKey: Key.smoothing) }
    }

    @Published var scale: TemperatureScale {
        didSet {
            if let data = try? JSONEncoder().encode(scale) {
                defaults.set(data, forKey: Key.scale)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        source = BatteryMonitor.Source(rawValue: defaults.string(forKey: Key.source) ?? "") ?? .max
        showLabel = defaults.bool(forKey: Key.showLabel)

        let interval = defaults.double(forKey: Key.pollInterval)
        pollInterval = Self.pollIntervalChoices.contains(interval) ? interval : 2

        unit = TemperatureUnit(rawValue: defaults.string(forKey: Key.unit) ?? "") ?? .celsius
        palette = ColorPalette(rawValue: defaults.string(forKey: Key.palette) ?? "") ?? .standard
        smoothing = defaults.object(forKey: Key.smoothing) as? Bool ?? true

        if let data = defaults.data(forKey: Key.scale),
           let stored = try? JSONDecoder().decode(TemperatureScale.self, from: data),
           stored.isValid {
            scale = stored
        } else {
            scale = .default
        }
    }

    func resetScale() {
        scale = .default
    }
}

extension BatteryMonitor.Source {
    var localizedTitle: String {
        switch self {
        case .battery1: return String(localized: "显示 Battery 1")
        case .battery2: return String(localized: "显示 Battery 2")
        case .max: return String(localized: "两者取最大值")
        }
    }
}

extension TemperatureUnit {
    var localizedTitle: String {
        switch self {
        case .celsius: return String(localized: "摄氏度 (°C)")
        case .fahrenheit: return String(localized: "华氏度 (°F)")
        }
    }
}

extension ColorPalette {
    var localizedTitle: String {
        switch self {
        case .standard: return String(localized: "标准")
        case .colorblind: return String(localized: "色弱友好")
        }
    }
}
