import Foundation

public enum UsageRange: Int, Sendable, CaseIterable {
    case week = 7, month = 30, quarter = 90, all = 0
}

public struct UsageStatistics: Sendable {
    public struct Point: Sendable, Hashable, Identifiable {
        /// The day, or the first of the month
        public var date: Date
        public var usage: Usage
        public var id: Date { date }
    }
    public struct Share: Sendable, Hashable, Identifiable {
        public var name: String?
        public var tokens: Int
        public var id: String { name ?? "" }
    }
    public var range: UsageRange
    public var total: Usage
    public var points: [Point]
    public var models: [Share]
    public var sources: [Share]
}

extension Store {
    public func record(
        _ usage: Usage, for source: UsageSource, at date: Date = .now, provider: ID? = nil,
        modelID: ID?, modelName: String?, assistantID: ID? = nil, chatID: ID? = nil
    ) throws {
        guard usage.total > 0 else { return }
        try database.run(
            """
            INSERT INTO usage_record (created_at, source, provider_id, model_id, model_name, assistant_id, conversation_id,
                prompt_tokens, completion_tokens, cached_tokens) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [.int(date.millis), .text(source.rawValue), provider.sql, modelID.sql, modelName.sql, assistantID.sql, chatID.sql,
             .int(usage.prompt), .int(usage.completion), .int(usage.cached)]
        )
    }

    /// Chat requests per day, keyed by yyyy-MM-dd
    public func requestsPerDay(since: Date) throws -> [String: Int] {
        Dictionary(try database.rows(
            """
            SELECT strftime('%Y-%m-%d', created_at / 1000, 'unixepoch', 'localtime') AS day, COUNT(*)
            FROM usage_record WHERE source = 'CHAT' AND created_at >= ? GROUP BY day
            """, [.int(since.millis)]
        ) { ($0.string(0), $0.int(1)) }) { $1 }
    }

    public func usage(_ range: UsageRange, settings: Settings, models list: ModelList = .empty, today: Date = .now) throws -> UsageStatistics {
        let calendar = Calendar(identifier: .gregorian)
        let end = calendar.startOfDay(for: today)
        let start = range == .all ? Date(millis: 0) : calendar.date(byAdding: .day, value: 1 - range.rawValue, to: end) ?? end
        let since = SQLValue.int(start.millis)
        let sums = "COALESCE(SUM(prompt_tokens), 0), COALESCE(SUM(completion_tokens), 0), COALESCE(SUM(cached_tokens), 0)"
        func usage(_ row: Database.Row, _ i: Int32) -> Usage { Usage(prompt: row.int(i), completion: row.int(i + 1), cached: row.int(i + 2)) }
        let total = try database.rows("SELECT \(sums) FROM usage_record WHERE created_at >= ?", [since]) { usage($0, 0) }.first
        let buckets = Dictionary(try database.rows(
            """
            SELECT strftime(?, created_at / 1000, 'unixepoch', 'localtime') AS bucket, \(sums)
            FROM usage_record WHERE created_at >= ? GROUP BY bucket ORDER BY bucket
            """, [.text(range == .all ? "%Y-%m-01" : "%Y-%m-%d"), since]
        ) { ($0.string(0), usage($0, 1)) }) { $1 }
        // Days without any use are shown as empty places
        var points: [UsageStatistics.Point] = []
        var date = range == .all ? DateText.parse(buckets.keys.min()) ?? end.addingTimeInterval(1) : start
        while date <= end {
            points.append(.init(date: date, usage: buckets[String(DateText.local(date).prefix(10))] ?? Usage()))
            date = calendar.date(byAdding: range == .all ? .month : .day, value: 1, to: date) ?? .distantFuture
        }
        let used = try database.rows(
            """
            SELECT model_id, MAX(model_name), SUM(prompt_tokens + completion_tokens) AS tokens
            FROM usage_record WHERE created_at >= ? GROUP BY COALESCE(model_id, model_name)
            """, [since]
        ) { (settings.model($0.text(0), in: list)?.title ?? ModelName.title(slug: $0.text(1)), $0.int(2)) }
        // The same model can have been saved under two ids
        let models = Dictionary(used, uniquingKeysWith: +).map { UsageStatistics.Share(name: $0.key, tokens: $0.value) }
            .sorted { ($0.tokens, $1.id) > ($1.tokens, $0.id) }
        let sources = try database.rows(
            """
            SELECT source, SUM(prompt_tokens + completion_tokens) AS tokens
            FROM usage_record WHERE created_at >= ? GROUP BY source ORDER BY tokens DESC
            """, [since]
        ) { UsageStatistics.Share(name: $0.string(0), tokens: $0.int(1)) }
        return UsageStatistics(range: range, total: total ?? Usage(), points: points, models: models, sources: sources)
    }
}
