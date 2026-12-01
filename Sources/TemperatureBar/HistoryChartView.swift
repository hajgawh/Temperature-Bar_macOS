import Charts
import SwiftUI
import TempBarKit

/// 菜单中迷你温度曲线的数据模型
final class HistoryModel: ObservableObject {
    @Published var samples: [TemperatureSample] = []
    @Published var unit: TemperatureUnit = .celsius
    @Published var scale: TemperatureScale = .default
    @Published var palette: ColorPalette = .standard
    @Published var window: TimeInterval = 30 * 60
}

struct HistoryChartView: View {
    @ObservedObject var model: HistoryModel

    static let size = CGSize(width: 280, height: 120)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("最近 30 分钟")
                Spacer()
                if let range = rangeText {
                    Text(verbatim: range).monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if model.samples.count < 2 {
                Text("正在收集数据…")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                chart
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var chart: some View {
        let unit = model.unit
        let now = model.samples.last?.date ?? Date()
        return Chart {
            ForEach(model.samples, id: \.date) { sample in
                LineMark(x: .value("时间", sample.date),
                         y: .value("温度", unit.convert(fromCelsius: sample.value)))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(lineGradient)
            }
            RuleMark(y: .value("爆表", unit.convert(fromCelsius: model.scale.critical)))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(Color(nsColor: model.palette.color(for: .critical)).opacity(0.6))
        }
        .chartXScale(domain: now.addingTimeInterval(-model.window)...now)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: .minute, count: 10)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3))
        }
        .accessibilityLabel(Text("最近 30 分钟"))
    }

    /// 按温度阈值分段着色：LinearGradient 在 LineMark 自身的包围盒（样本 min...max）内插值，
    /// 因此需用样本自身的高低点而非 yDomain 来归一化各阈值位置
    private var lineGradient: LinearGradient {
        let values = model.samples.map(\.value)
        let lo = values.min() ?? model.scale.barMin
        let hi = values.max() ?? lo
        let scale = model.scale
        let palette = model.palette

        func color(_ level: HeatLevel) -> Color {
            Color(nsColor: palette.color(for: level))
        }

        let span = hi - lo
        guard span > 0.001 else {
            let c = color(scale.rawLevel(for: lo))
            return LinearGradient(colors: [c, c], startPoint: .bottom, endPoint: .top)
        }

        var stops: [Gradient.Stop] = [
            .init(color: color(scale.rawLevel(for: lo)), location: 0)
        ]
        let boundaries: [(Double, HeatLevel, HeatLevel)] = [
            (scale.barMin, .cool, .normal),
            (scale.warm, .normal, .warm),
            (scale.hot, .warm, .hot),
            (scale.critical, .hot, .critical),
        ]
        let eps: CGFloat = 0.004
        for (threshold, below, above) in boundaries where threshold > lo && threshold < hi {
            let p = CGFloat((threshold - lo) / span)
            stops.append(.init(color: color(below), location: max(0, p - eps)))
            stops.append(.init(color: color(above), location: min(1, p + eps)))
        }
        stops.append(.init(color: color(scale.rawLevel(for: hi)), location: 1))

        return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
    }

    /// Y 轴范围（摄氏度）：覆盖数据与爆表线，至少 4 度跨度
    private var yDomainCelsius: ClosedRange<Double> {
        let values = model.samples.map(\.value) + [model.scale.critical]
        var lo = values.min() ?? model.scale.barMin
        var hi = values.max() ?? model.scale.critical
        if hi - lo < 4 {
            let mid = (hi + lo) / 2
            lo = mid - 2
            hi = mid + 2
        }
        return (lo - 0.5)...(hi + 0.5)
    }

    private var yDomain: ClosedRange<Double> {
        let c = yDomainCelsius
        return model.unit.convert(fromCelsius: c.lowerBound)...model.unit.convert(fromCelsius: c.upperBound)
    }

    private var rangeText: String? {
        guard let lo = model.samples.map(\.value).min(), let hi = model.samples.map(\.value).max() else { return nil }
        return "\(model.unit.format(lo)) – \(model.unit.format(hi))"
    }
}
