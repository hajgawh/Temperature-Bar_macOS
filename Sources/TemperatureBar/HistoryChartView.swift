import Charts
import SwiftUI
import TempBarKit

final class HistoryModel: ObservableObject {
    @Published var samples: [SensorSample] = []
    @Published var latest = BatteryMonitor.Reading()
    @Published var source: BatteryMonitor.Source = .max
    @Published var unit: TemperatureUnit = .celsius
    @Published var scale: TemperatureScale = .default
    @Published var palette: ColorPalette = .standard
}

struct HistoryChartView: View {
    @ObservedObject var model: HistoryModel

    static let size = CGSize(width: 352, height: 178)

    private var powerColor: Color { model.palette == .standard ? .blue : .purple }

    private var status: String {
        let r = model.latest
        if r.isCharging == true { return String(localized: "充电中") }
        if r.externalConnected == false { return String(localized: "电池供电") }
        if r.externalConnected == true && r.isCharging == false { return String(localized: "已接电，未充电") }
        return String(localized: "充电状态未知")
    }

    var body: some View {
        let power = SensorPoint.series(model.samples) { $0.systemWatts }
        let temp = SensorPoint.series(model.samples) { $0.value(for: model.source) }
        let range = temp.map(\.value)
        let watts = model.latest.systemWatts.map { String(format: "%.1fW", $0) } ?? "—"
        VStack(spacing: 5) {
            HStack {
                Text("最近 30 分钟")
                Spacer()
                Text(verbatim: status)
            }
            .foregroundStyle(.secondary)
            HStack {
                Label {
                    HStack(spacing: 4) {
                        Text("整机功耗")
                        Text(verbatim: watts)
                    }
                } icon: {
                    Image(systemName: "bolt.fill").foregroundStyle(powerColor)
                }
                Spacer()
                if let lo = range.min(), let hi = range.max() {
                    Label {
                        Text(verbatim: model.unit.compactFormat(lo) + " – " + model.unit.format(hi))
                    } icon: {
                        Image(systemName: "thermometer.medium")
                            .foregroundStyle(color(model.scale.rawLevel(for: temp.last?.value ?? hi)))
                    }
                }
            }
            .monospacedDigit()

            if power.count < 2 && temp.count < 2 {
                Text("正在收集数据…")
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                chart(power: power, temp: temp)
            }
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func chart(power: [SensorPoint], temp: [SensorPoint]) -> some View {
        let unit = model.unit
        let now = model.samples.last?.date ?? Date()
        let times = (0...3).map { now.addingTimeInterval(Double($0 - 3) * SensorHistory.window / 3) }
        let critical = unit.convert(fromCelsius: model.scale.critical)
        let axes = HistoryAxes(temperatures: temp.map { unit.convert(fromCelsius: $0.value) },
                               maxWatts: power.map(\.value).max() ?? 0)
        let gradient = lineGradient(domain: axes.domain)
        return Chart {
            ForEach(power, id: \.date) { point in
                LineMark(x: .value("时间", point.date),
                         y: .value("整机功耗", axes.position(watts: point.value)),
                         series: .value("整机功耗", "p\(point.segment)"))
                    .foregroundStyle(powerColor.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityValue(Text(verbatim: String(format: "%.1fW", point.value)))
            }
            ForEach(temp, id: \.date) { point in
                LineMark(x: .value("时间", point.date),
                         y: .value("温度", unit.convert(fromCelsius: point.value)),
                         series: .value("温度", "t\(point.segment)"))
                    .foregroundStyle(gradient)
                    .alignsMarkStylesWithPlotArea()
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
            if !temp.isEmpty && axes.domain.contains(critical) {
                RuleMark(y: .value("爆表", critical))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(color(.critical).opacity(0.6))
            }
        }
        .chartXScale(domain: now.addingTimeInterval(-SensorHistory.window)...now)
        .chartYScale(domain: axes.domain)
        .chartXAxis {
            AxisMarks(values: times) { tick in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour().minute(), centered: false,
                               anchor: tick.index == 0 ? .topLeading : tick.index == 3 ? .topTrailing : .top)
            }
        }
        .chartYAxis {
            if !power.isEmpty {
                AxisMarks(position: .leading, values: axes.wattTicks.map(axes.position)) { tick in
                    AxisTick()
                    if axes.wattTicks.indices.contains(tick.index) {
                        AxisValueLabel {
                            Text(verbatim: String(format: "%.0fW", axes.wattTicks[tick.index]))
                                .foregroundStyle(Color.primary)
                        }
                    }
                }
            }
            if !temp.isEmpty {
                AxisMarks(position: .trailing, values: axes.temperatureTicks) { tick in
                    AxisGridLine()
                    if let value = tick.as(Double.self) {
                        AxisValueLabel {
                            Text(verbatim: String(format: "%.0f", value) + unit.symbol)
                                .foregroundStyle(Color.primary)
                        }
                    }
                }
            }
        }
        .accessibilityLabel(Text("最近 30 分钟"))
    }

    private func color(_ level: HeatLevel) -> Color {
        Color(nsColor: model.palette.color(for: level))
    }

    private func lineGradient(domain: ClosedRange<Double>) -> LinearGradient {
        let scale = model.scale
        let boundaries: [(Double, HeatLevel, HeatLevel)] = [
            (scale.barMin, .cool, .normal),
            (scale.warm, .normal, .warm),
            (scale.hot, .warm, .hot),
            (scale.critical, .hot, .critical),
        ]
        var stops: [Gradient.Stop] = []
        for (threshold, below, above) in boundaries {
            let value = model.unit.convert(fromCelsius: threshold)
            let p = (value - domain.lowerBound) / (domain.upperBound - domain.lowerBound)
            let position = min(1, max(0, p))
            stops.append(.init(color: color(below), location: position))
            stops.append(.init(color: color(above), location: position))
        }
        return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
    }
}
