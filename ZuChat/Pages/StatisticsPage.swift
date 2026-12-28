import SwiftUI
import ZuChatCore

struct StatisticsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var requests: [String: Int] = [:]
    @State private var counts: (chats: Int, messages: Int) = (0, 0)
    @State private var usage: UsageStatistics?
    @State private var range = UsageRange.month

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Card { Heatmap(requests: requests) }
                HStack(spacing: 14) {
                    number("Total Conversations", counts.chats.formatted(), "bubble.left.and.bubble.right")
                    number("Total Messages", counts.messages.formatted(), "text.bubble")
                }
                number("App Launch Count", app.launches.formatted(), "arrow.up.forward.app")
                Text("Token usage").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10).padding(.leading, 4)
                Picker("Period", selection: $range) {
                    Text("7 days").tag(UsageRange.week)
                    Text("30 days").tag(UsageRange.month)
                    Text("90 days").tag(UsageRange.quarter)
                    Text("All").tag(UsageRange.all)
                }
                .pickerStyle(.segmented)
                if let usage {
                    if usage.total.total == 0 {
                        Card { Text("No token usage in this period").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 24) }
                    } else { tokens(usage) }
                }
            }
            .padding(16)
        }
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Statistics")
        .navigationBarTitleDisplayMode(.large)
        .task(id: range) {
            let store = engine.store, settings = engine.settings, range = range
            let result = await Task.detached {
                (try? store.requestsPerDay(since: Date.now.addingTimeInterval(-380 * 86400)), try? store.count("ConversationEntity"), try? store.count("message_node"),
                 try? store.usage(range, settings: settings))
            }.value
            requests = result.0 ?? [:]
            counts = (result.1 ?? 0, result.2 ?? 0)
            withAnimation(.smooth) { usage = result.3 }
        }
    }

    @ViewBuilder private func tokens(_ usage: UsageStatistics) -> some View {
        HStack(spacing: 14) {
            number("Input Tokens", usage.total.prompt.short, "arrow.up")
            number("Output Tokens", usage.total.completion.short, "arrow.down")
        }
        HStack(spacing: 14) {
            number("Cached Tokens", usage.total.cached.short, "tray.full")
            number("Cache hit rate", usage.total.prompt > 0 ? "\(Int((Double(usage.total.cached) / Double(usage.total.prompt) * 100).rounded()))%" : "–", "scope")
        }
        Card { Trend(usage: usage) }.id(usage.range)
        Card { Ranking(title: "By model", shares: usage.models.map { ($0.name ?? "Unknown model", $0.tokens) }) }
        Card { Ranking(title: "By source", shares: usage.sources.map { (Self.sources[$0.name ?? ""] ?? $0.name ?? "Other", $0.tokens) }) }
    }

    private static let sources = ["CHAT": "Chat", "COMPRESSION": "Compression", "TITLE": "Titles", "MEMORY": "Memory", "SUGGESTION": "Suggestions", "OCR": "OCR"]

    private func number(_ title: String, _ value: String, _ symbol: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                IconCircle(symbol: symbol)
                Text(value).font(.title2.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                Text(title).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Card<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder var content: Content
    var body: some View { content.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(theme.card, in: .rect(cornerRadius: 26)) }
}

/// One square per day for a year, one column per week
private struct Heatmap: View {
    @Environment(\.theme) private var theme
    let requests: [String: Int]

    private static let side = 13.0, gap = 3.0, weeks = 53

    var body: some View {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: .now)
        let start = calendar.date(byAdding: .day, value: 1 - calendar.component(.weekday, from: today) - (Self.weeks - 1) * 7, to: today)!
        let highest = max(requests.values.max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 12) {
            Text("Chat Heatmap").font(.headline)
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    ForEach(0..<7, id: \.self) { day in
                        Text([1: "Mon", 3: "Wed", 5: "Fri"][day] ?? "").frame(height: Self.side)
                    }
                }
                .padding(.top, 17)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: Self.gap) {
                        ForEach(0..<Self.weeks, id: \.self) { week in
                            let first = calendar.date(byAdding: .day, value: week * 7, to: start)!
                            VStack(alignment: .leading, spacing: Self.gap) {
                                Text(week > 0 && calendar.component(.day, from: first) <= 7 ? first.formatted(.dateTime.month(.abbreviated)) : "")
                                    .fixedSize()
                                    .frame(width: Self.side, height: 14, alignment: .leading)
                                ForEach(0..<7, id: \.self) { day in
                                    let date = calendar.date(byAdding: .day, value: day, to: first)!
                                    let count = requests[String(DateText.local(date).prefix(10))] ?? 0
                                    RoundedRectangle(cornerRadius: 3.5)
                                        .fill(date > today ? AnyShapeStyle(.clear) : color(count == 0 ? 0 : 1 + min(3, count * 4 / (highest + 1))))
                                        .frame(width: Self.side, height: Self.side)
                                        .accessibilityHidden(count == 0)
                                        .accessibilityLabel("\(date.dayTitle): \(count) chats")
                                }
                            }
                        }
                    }
                }
                .defaultScrollAnchor(.trailing)
            }
            HStack(spacing: Self.gap) {
                Spacer()
                Text("Less").padding(.trailing, 3)
                ForEach(0..<5, id: \.self) { RoundedRectangle(cornerRadius: 3.5).fill(color($0)).frame(width: Self.side, height: Self.side) }
                Text("More").padding(.leading, 3)
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func color(_ level: Int) -> AnyShapeStyle {
        level == 0 ? AnyShapeStyle(.quaternary) : AnyShapeStyle(theme.accent.opacity([0.3, 0.5, 0.75, 1][level - 1]))
    }
}

/// Columns over time. A tap shows the numbers of one day.
private struct Trend: View {
    @Environment(\.theme) private var theme
    let usage: UsageStatistics
    @State private var selected: UsageStatistics.Point?

    var body: some View {
        let isMonthly = usage.range == .all
        let shown = selected?.usage ?? usage.total
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(isMonthly ? "Monthly usage" : "Daily usage").font(.headline)
                Spacer()
                Text(selected.map { $0.date.formatted(isMonthly ? .dateTime.month(.wide).year() : .dateTime.day().month(.wide)) } ?? "Total for this period")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                key("Input", max(0, shown.prompt - shown.cached), theme.accent)
                key("Cached", shown.cached, theme.accent.opacity(0.4))
                key("Output", shown.completion, .orange)
            }
            GeometryReader { space in
                let highest = Double(max(usage.points.map(\.usage.total).max() ?? 1, 1)), height = space.size.height
                let gap = usage.points.count > 40 ? 1.0 : 3.0
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(usage.points) { point in
                        let scale = height / highest
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            VStack(spacing: 0) {
                                Color.orange.frame(height: Double(point.usage.completion) * scale)
                                theme.accent.opacity(0.4).frame(height: Double(point.usage.cached) * scale)
                                theme.accent.frame(height: Double(max(0, point.usage.prompt - point.usage.cached)) * scale)
                            }
                            .frame(maxWidth: 34)
                            .frame(minHeight: point.usage.total > 0 ? 3 : 0)
                            .clipShape(.rect(cornerRadius: gap == 1 ? 1 : 4))
                        }
                        .frame(maxWidth: .infinity)
                        .opacity(selected == nil || selected == point ? 1 : 0.35)
                        .contentShape(.rect)
                        .onTapGesture { withAnimation(.snappy) { selected = selected == point ? nil : point } }
                        .accessibilityElement()
                        .accessibilityLabel("\(point.date.dayTitle): \(point.usage.total.formatted()) tokens")
                        .accessibilityHidden(point.usage.total == 0)
                    }
                }
            }
            .frame(height: 150)
            HStack {
                ForEach([usage.points.first, usage.points.count > 2 ? usage.points[usage.points.count / 2] : nil, usage.points.count > 1 ? usage.points.last : nil].compactMap(\.self)) { point in
                    if point != usage.points.first { Spacer() }
                    Text(point.date.formatted(isMonthly ? .dateTime.month(.abbreviated).year() : .dateTime.day().month(.abbreviated)))
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func key(_ name: String, _ tokens: Int, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(name) \(tokens.short)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary).contentTransition(.numericText())
        }
    }
}

private struct Ranking: View {
    @Environment(\.theme) private var theme
    let title: String
    let shares: [(String, Int)]

    var body: some View {
        let total = max(shares.reduce(0) { $0 + $1.1 }, 1)
        let rest = shares.dropFirst(8).reduce(0) { $0 + $1.1 }
        let rows = shares.prefix(8) + (rest > 0 ? [("Other", rest)] : [])
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(row.0).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text("\(row.1.short) · \(Int((Double(row.1) / Double(total) * 100).rounded()))%").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    GeometryReader { space in
                        Capsule().fill(.quaternary)
                        Capsule().fill(theme.accent).frame(width: max(6, space.size.width * Double(row.1) / Double(max(rows.first?.1 ?? 1, rest, 1))))
                    }
                    .frame(height: 6)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
