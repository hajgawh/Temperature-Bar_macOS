import Foundation

/// 同一次轮询的原始读数。温度始终为摄氏度，不应用显示平滑、数据源选择或兜底。
public struct SensorSample: Equatable {
    public let date: Date
    public let reading: BatteryMonitor.Reading
    public let startsSegment: Bool
}

public struct SensorHistory {
    public static let window: TimeInterval = 30 * 60
    public private(set) var samples: [SensorSample] = []
    private var interrupted = false

    public init() {}

    public mutating func interrupt() {
        interrupted = true
    }

    public mutating func append(_ reading: BatteryMonitor.Reading, at date: Date, pollInterval: TimeInterval) {
        let elapsed = samples.last.map { date.timeIntervalSince($0.date) }
        if let elapsed, elapsed < 0 { samples.removeAll() } // 系统时钟回拨
        let startsSegment = interrupted || samples.isEmpty || (elapsed ?? 0) > 2 * pollInterval
        samples.append(SensorSample(date: date, reading: reading, startsSegment: startsSegment))
        interrupted = false
        prune(now: date)
    }

    public mutating func prune(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Self.window)
        let expired = samples.prefix { $0.date < cutoff }.count
        if expired > 0 { samples.removeFirst(expired) }
    }
}

/// 每条曲线单独分段。某个传感器缺失时，另一条曲线仍能连续显示。
public struct SensorPoint {
    public let date: Date
    public let value: Double
    public let segment: Int

    public static func series(_ samples: [SensorSample],
                              value: (BatteryMonitor.Reading) -> Double?) -> [Self] {
        var segment = 0
        return samples.compactMap { sample in
            if sample.startsSegment { segment += 1 }
            guard let v = value(sample.reading) else {
                segment += 1
                return nil
            }
            return Self(date: sample.date, value: v, segment: segment)
        }
    }
}

/// 两轴只共用绘图区。温度按实测范围取整，功耗从 0W 起，分别选择刻度间隔。
public struct HistoryAxes {
    public let domain: ClosedRange<Double>
    public let temperatureTicks: [Double]
    public let wattTicks: [Double]

    public init(temperatures: [Double], maxWatts: Double) {
        let lo = temperatures.min() ?? 0
        let hi = temperatures.max() ?? lo
        let step = max(1, ceil((hi - lo) / 4))
        let bottom = floor((lo - 0.25) / step) * step
        let top = ceil((hi + 0.25) / step) * step
        let extra = max(0, 4 - (top - bottom) / step)
        let first = bottom - floor(extra / 2) * step
        let last = top + ceil(extra / 2) * step
        domain = first...last
        temperatureTicks = Array(stride(from: first, through: last, by: step))

        let increment = [1.0, 2, 3, 5, 10, 15, 20, 25, 50].first { $0 * 5 >= maxWatts }
            ?? ceil(maxWatts / 5)
        let count = max(3, Int(ceil(maxWatts / increment)))
        wattTicks = (0...count).map { Double($0) * increment }
    }

    /// Swift Charts 只有一个 Y 坐标空间，投影不改变任一轴的数据范围。
    public func position(watts: Double) -> Double {
        domain.lowerBound + (domain.upperBound - domain.lowerBound) * (watts / (wattTicks.last ?? 1))
    }
}
