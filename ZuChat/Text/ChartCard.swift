import Charts
import SwiftUI
import ZuChatCore

/// A chart made by the assistant
struct ChartCard: View {
    @Environment(\.theme) private var theme
    let data: ChartData

    private static let colors = [0x3B82F6, 0xF59E0B, 0x10B981, 0xEF4444, 0x8B5CF6, 0x06B6D4, 0xEC4899, 0x84CC16, 0xF97316, 0x6366F1, 0x14B8A6, 0xA16207]

    private struct Item: Identifiable {
        let id: String
        let series: String
        let point: ChartData.Point
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = data.title { Text(title).font(.headline) }
            chart
                .chartForegroundStyleScale(domain: names, range: names.indices.map(color))
                .chartLegend(data.series.count > 1 ? .visible : .hidden)
                .chartXAxisLabel(data.x.title ?? "", alignment: .center)
                .chartYAxisLabel(data.y.title ?? "")
                .chartYScale(domain: domain(data.y, \.y, startsAtZero: data.style == .bar), type: data.y.isLog ? .log : .linear)
                .frame(height: 260)
        }
        .padding(16)
        .background(theme.code, in: .rect(cornerRadius: Corner.block))
    }

    @ViewBuilder private var chart: some View {
        if data.style == .scatter {
            Chart(items) { item in
                PointMark(x: .value(data.x.title ?? "x", item.point.x), y: .value(data.y.title ?? "y", item.point.y))
                    .foregroundStyle(by: .value("Series", item.series))
            }
            .chartXScale(domain: domain(data.x, \.x, startsAtZero: false), type: data.x.isLog ? .log : .linear)
        } else {
            let count = data.series.map(\.points.count).max() ?? 0
            let step = max(1, Int((Double(count) / 6).rounded(.up)))
            Chart(items) { item in
                let x = PlottableValue.value(data.x.title ?? "x", String(Int(item.point.x)))
                let y = PlottableValue.value(data.y.title ?? "y", item.point.y)
                if data.style == .bar {
                    BarMark(x: x, y: y)
                        .foregroundStyle(by: .value("Series", item.series))
                        .position(by: .value("Series", item.series))
                        .cornerRadius(4)
                } else {
                    LineMark(x: x, y: y)
                        .foregroundStyle(by: .value("Series", item.series))
                        .interpolationMethod(.monotone)
                    if count <= 40 {
                        PointMark(x: x, y: y).foregroundStyle(by: .value("Series", item.series)).symbolSize(24)
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: stride(from: 0, to: count, by: step).map(String.init)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let index = value.as(String.self).flatMap(Int.init) { Text(label(index)).lineLimit(1) }
                    }
                }
            }
        }
    }

    /// Names must differ to be told apart
    private var names: [String] {
        data.series.enumerated().map { index, series in
            data.series.prefix(index).contains { $0.name == series.name } ? "\(series.name) (\(index + 1))" : series.name
        }
    }

    private var items: [Item] {
        zip(data.series, names).flatMap { series, name in
            series.points.enumerated().map { Item(id: "\(name) \($0.offset)", series: name, point: $0.element) }
        }
    }

    private func color(_ index: Int) -> Color {
        data.series[index].color.flatMap(RunsText.color) ?? RGB(Self.colors[index % Self.colors.count]).color
    }

    private func label(_ index: Int) -> String {
        data.x.labels.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? String(index + 1)
    }

    private func domain(_ axis: ChartData.Axis, _ value: KeyPath<ChartData.Point, Double>, startsAtZero: Bool) -> ClosedRange<Double> {
        let values = data.series.flatMap { $0.points.map { $0[keyPath: value] } }
        var low = values.min() ?? 0, high = values.max() ?? 1
        if axis.isLog {
            low = pow(10, log10(max(low, .leastNormalMagnitude)).rounded(.down))
            high = pow(10, log10(max(high, .leastNormalMagnitude)).rounded(.up))
        } else {
            if startsAtZero { low = min(low, 0); high = max(high, 0) }
            let room = max(high - low, abs(high) * 0.01, 1e-9) * 0.08
            if !startsAtZero || low < 0 { low -= room }
            if !startsAtZero || high > 0 { high += room }
        }
        low = axis.min ?? low
        high = axis.max ?? high
        return low < high ? low...high : low...(low + 1)
    }
}
