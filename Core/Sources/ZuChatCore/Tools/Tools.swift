import Foundation

extension JSON {
    /// The schema of a tool's input: field names with their type and description
    static func input(_ fields: KeyValuePairs<String, JSON>, required: [String] = []) -> JSON {
        var schema: [String: JSON] = ["type": "object", "properties": .object(Dictionary(fields.map { ($0.key, $0.value) }) { $1 })]
        if !required.isEmpty { schema["required"] = .array(required.map(JSON.string)) }
        return .object(schema)
    }

    static func field(_ type: String, _ description: String, options: [String]? = nil, items: JSON? = nil) -> JSON {
        .fields([
            "type": .string(type), "description": .string(description),
            "enum": options.map { .array($0.map(JSON.string)) }, "items": items,
        ])
    }

    func required(_ key: String) throws -> String {
        guard let value = self[key].content else { throw APIError("\(key) is required") }
        return value
    }
}

extension [Part] {
    static func result(_ json: JSON) -> [Part] { [.text(json.text)] }
    static func failure(_ code: String, _ message: String) -> [Part] { .result(["error": .string(code), "message": .string(message)]) }
}

/// What a calendar holds, as the calendar tools see it
public struct CalendarEvent: Sendable {
    public var id: String
    public var title: String
    public var notes: String
    public var location: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendar: String
    public init(
        id: String = "", title: String, notes: String = "", location: String = "",
        start: Date, end: Date, isAllDay: Bool = false, calendar: String = ""
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.location = location
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendar = calendar
    }
}

/// Parts of the phone the tools need. The app provides them; tests replace them.
public struct Device: Sendable {
    public var placeholders = Placeholders()
    public var readClipboard: @Sendable () async -> String = { "" }
    public var writeClipboard: @Sendable (String) async -> Void = { _ in }
    /// The result as JSON, with `result` or `error` and perhaps `logs`
    public var javaScript: @Sendable (String) async -> JSON = { _ in ["error": "JavaScript is not available"] }
    /// nil without permission
    public var events: @Sendable (Date, Date) async throws -> [CalendarEvent]? = { _, _ in nil }
    public var addEvent: @Sendable (CalendarEvent) async throws -> String? = { _ in nil }
    /// Reads an attachment for sending, making large photos smaller
    public var media: @Sendable (URL) -> Media? = { url in
        guard let data = try? Data(contentsOf: url) else { return nil }
        return Media(mime: Files.mime(url.pathExtension), base64: data.base64EncodedString())
    }
    public var pdfText: @Sendable (URL) -> String? = { _ in nil }
    /// Writes a title for the text of a chat without OpenRouter. Throws where that is not possible.
    public var title: @Sendable (String) async throws -> String = { _ in throw APIError("Not available on this device") }
    public init() {}
}

public enum LocalTools {
    public static let askUser = "ask_user"
    public static let chart = "chart_display"

    static func build(_ enabled: [LocalTool], on device: Device) -> [Tool] {
        LocalTool.allCases.filter(enabled.contains).flatMap { option -> [Tool] in
            switch option {
            case .javascript: [javaScript(device)]
            case .time: [time]
            case .clipboard: [clipboard(device)]
            case .askUser: [askUserTool]
            case .calendar: [calendarQuery(device), calendarCreate(device)]
            case .chart: [chartTool]
            }
        }
    }

    private static func javaScript(_ device: Device) -> Tool {
        Tool(
            name: "eval_javascript",
            description: """
                Execute JavaScript code using the JavaScriptCore engine (ES2020 and later). \
                The result is the value of the last expression in the code. \
                For calculations with decimals, use toFixed() to control precision. \
                Console output (log/info/warn/error) is captured and returned in 'logs' field. \
                No DOM or Node.js APIs available. \
                Example: '1 + 2' returns 3; 'const x = 5; x * 2' returns 10.
                """,
            schema: .input(["code": .field("string", "The JavaScript code to execute")], required: ["code"])
        ) { .result(await device.javaScript(try $0.required("code"))) }
    }

    private static let time = Tool(
        name: "get_time_info",
        description: """
            Get the current local date and time info from the device. \
            Returns year/month/day, weekday, ISO date/time strings, timezone, and timestamp.
            """,
        schema: .input([:])
    ) { _ in
        let now = Date.now
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .weekday], from: now)
        let local = String(DateText.local(now).prefix(19))
        let offset = offset(now)
        return .result([
            "year": .int(c.year ?? 0), "month": .int(c.month ?? 0), "day": .int(c.day ?? 0),
            "weekday": .string(now.formatted(.dateTime.weekday(.wide))),
            "weekday_index": .int(((c.weekday ?? 1) + 5) % 7 + 1),
            "date": .string(String(local.prefix(10))), "time": .string(String(local.suffix(8))),
            "datetime": .string(local + offset), "timezone": .string(TimeZone.current.identifier),
            "utc_offset": .string(offset), "timestamp_ms": .int(now.millis),
        ])
    }

    private static func offset(_ date: Date) -> String {
        let minutes = TimeZone.current.secondsFromGMT(for: date) / 60
        return String(format: "%@%02d:%02d", minutes < 0 ? "-" : "+", abs(minutes) / 60, abs(minutes) % 60)
    }

    private static func clipboard(_ device: Device) -> Tool {
        Tool(
            name: "clipboard_tool",
            description: """
                Read or write plain text from the device clipboard. \
                Use action: read or write. For write, provide text. \
                Do NOT write to the clipboard unless the user has explicitly requested it.
                """,
            schema: .input([
                "action": .field("string", "Operation to perform: read or write", options: ["read", "write"]),
                "text": .field("string", "Text to write to the clipboard (required for write)"),
            ], required: ["action"])
        ) { input in
            switch try input.required("action") {
            case "read": return .result(["text": .string(await device.readClipboard())])
            case "write":
                let text = try input.required("text")
                await device.writeClipboard(text)
                return .result(["success": true, "text": .string(text)])
            case let action: throw APIError("unknown action: \(action), must be one of [read, write]")
            }
        }
    }

    private static let askUserTool = Tool(
        name: askUser,
        description: """
            Ask the user one or more questions when you need clarification, additional information, or confirmation. \
            Each question can optionally provide a list of suggested options for the user to choose from. \
            The user may provide a free-text answer for every question, including single and multi selection questions. \
            For multi selection questions, custom text can be combined with selected options. \
            The answers will be returned as a JSON object mapping question IDs to the user's responses.
            """,
        schema: .input([
            "questions": .field("array", "List of questions to ask the user", items: .input([
                "id": .field("string", "Unique identifier for this question"),
                "question": .field("string", "The question text to display to the user"),
                "options": .field("array", "Optional list of suggested options for the user to choose from",
                                  items: ["type": "string"]),
                "selection_type": .field(
                    "string",
                    "Answer type: text (free text input, default), single (select one option or enter custom text), "
                        + "multi (select options and/or enter custom text)",
                    options: ["text", "single", "multi"]
                ),
            ], required: ["id", "question"])),
        ], required: ["questions"]),
        needsApproval: { _ in true }
    ) { _ in throw APIError("The user did not answer") }

    // MARK: Calendar

    private static let noPermission = [Part].failure(
        "NO_PERMISSION",
        "Calendar permission is not granted. Please ask the user to allow calendar access in the assistant's local tools settings."
    )

    private static var zone: String {
        "The device timezone is '\(TimeZone.current.identifier)' (UTC offset \(offset(.now))); "
            + "times without an explicit offset are interpreted in this timezone."
    }

    static func parseTime(_ text: String) throws -> Date {
        let text = text.trimmed
        if let millis = Int(text), text.count > 8 { return Date(millis: millis) }
        if text.count == 10 || (text.contains("T") && text.wholeMatch(of: /.*T.*([Z]|[+\-]\d\d:?\d\d)/) == nil),
           let date = DateText.parse(text) { return date }
        for style in [Date.ISO8601FormatStyle(), Date.ISO8601FormatStyle(includingFractionalSeconds: true)] {
            if let date = try? style.parse(text) { return date }
        }
        throw APIError("Cannot parse time: \(text)")
    }

    private static func calendarQuery(_ device: Device) -> Tool {
        Tool(
            name: "calendar_query",
            description: """
                Query calendar events on the user's device within a time range. \
                Specify a custom interval with 'begin'/'end', or use the 'range' preset (today/week/month). \
                Returns a list of events with title, description, location, start/end times, and calendar info. \(zone)
                """,
            schema: .input([
                "begin": .field(
                    "string", "Start time (inclusive). Accepts an ISO-8601 date 'yyyy-MM-dd', a local date-time "
                        + "'yyyy-MM-ddTHH:mm:ss', an offset date-time, or epoch milliseconds. When provided, 'range' is ignored."
                ),
                "end": .field("string", "End time (exclusive), same formats as 'begin'. Defaults to now."),
                "range": .field(
                    "string", "Convenience preset, used only when 'begin' is omitted: today, week, or month. Default today.",
                    options: ["today", "week", "month"]
                ),
                "query": .field("string", "Optional keyword to filter events by title (case-insensitive substring match)."),
                "limit": .field("integer", "Maximum number of events to return. Default 20."),
            ])
        ) { input in
            var calendar = Calendar.current
            calendar.firstWeekday = 2
            let unit: Calendar.Component = switch input["range"].string {
            case "week": .weekOfYear
            case "month": .month
            default: .day
            }
            var (start, end) = (Date.now, Date.now)
            do {
                if let interval = calendar.dateInterval(of: unit, for: .now) { (start, end) = (interval.start, interval.end) }
                if let begin = input["begin"].content {
                    start = try parseTime(begin)
                    end = .now
                }
                if let text = input["end"].content { end = try parseTime(text) }
            } catch { return .failure("INVALID_TIME", error.localizedDescription) }
            guard start < end else { return .failure("INVALID_RANGE", "begin must be earlier than end.") }
            guard var events = try await device.events(start, end) else { return noPermission }
            if let query = input["query"].string?.nonBlank { events.removeAll { !$0.title.localizedCaseInsensitiveContains(query) } }
            let shown = events.prefix(min(max(input["limit"].int ?? 20, 1), 100)).map { event -> JSON in
                func time(_ date: Date) -> JSON {
                    let text = DateText.local(date)
                    return .string(event.isAllDay ? String(text.prefix(10)) : text.prefix(19) + offset(date))
                }
                return [
                    "id": .string(event.id), "title": .string(event.title), "description": .string(event.notes),
                    "location": .string(event.location), "start": time(event.start), "end": time(event.end),
                    "all_day": .bool(event.isAllDay), "calendar": .string(event.calendar),
                ]
            }
            return .result(["count": .int(shown.count), "events": .array(Array(shown))])
        }
    }

    private static func calendarCreate(_ device: Device) -> Tool {
        let formats = "Accepts an ISO-8601 date 'yyyy-MM-dd', a local date-time 'yyyy-MM-ddTHH:mm:ss', "
            + "an offset date-time, or epoch milliseconds."
        return Tool(
            name: "calendar_create",
            description: """
                Create a new calendar event on the user's device. \
                Requires title and start time at minimum. End time defaults to 1 hour after start. \(zone)
                """,
            schema: .input([
                "title": .field("string", "Event title."), "description": .field("string", "Event description or notes."),
                "location": .field("string", "Event location."), "start": .field("string", "Start time. \(formats)"),
                "end": .field("string", "End time, same formats as 'start'. Defaults to 1 hour after start."),
                "all_day": .field("boolean", "Whether this is an all-day event. Default false."),
            ], required: ["title", "start"]),
            needsApproval: { _ in true }
        ) { input in
            guard let title = input["title"].string?.nonBlank, let begin = input["start"].content?.nonBlank else {
                return .failure("MISSING_REQUIRED", "Both 'title' and 'start' are required.")
            }
            let allDay = input["all_day"].bool ?? false
            var event: CalendarEvent
            do {
                let start = try parseTime(begin)
                let end = try input["end"].content.map(parseTime) ?? start.addingTimeInterval(3600)
                event = CalendarEvent(title: title, start: start, end: end, isAllDay: allDay)
                // The end given is the day after the last one, while iOS counts the last day itself
                if allDay {
                    event.end = input["end"].isNull ? start : end.addingTimeInterval(-1)
                }
            } catch { return .failure("INVALID_TIME", error.localizedDescription) }
            guard allDay ? event.start <= event.end : event.start < event.end else {
                return .failure("INVALID_RANGE", "end must be later than start.")
            }
            event.notes = input["description"].string ?? ""
            event.location = input["location"].string ?? ""
            guard let id = try await device.addEvent(event) else { return noPermission }
            return .result([
                "success": true, "event_id": .string(id), "title": .string(title),
                "start": .string(String(DateText.local(event.start).prefix(19))),
                "end": .string(String(DateText.local(event.end).prefix(19))), "all_day": .bool(allDay),
            ])
        }
    }

    // MARK: Charts

    private static let axis: JSON = .input([
        "title": .field("string", "Axis title, usually including the unit."),
        "data": .field(
            "array", "Category labels (e.g. months) for line/bar charts, aligned with series values. "
                + "Only allowed on x_axis, and not for scatter charts.", items: ["type": "string"]
        ),
        "min": .field("number", "Lower bound of the display range. Allowed on y_axis for line charts and on both axes for scatter charts."),
        "max": .field("number", "Upper bound of the display range. Allowed on y_axis for line charts and on both axes for scatter charts."),
        "scale": .field(
            "string", "Scale type, default linear. Log is allowed on y_axis for all charts and on x_axis for scatter charts only.",
            options: ["linear", "log"]
        ),
        "format": .field("string", "Label format: f-style for numbers (e.g. '.1f'). Some clients may ignore it."),
    ])

    private static let chartTool = Tool(
        name: chart,
        description: """
            Display a line, bar, or scatter chart to the user inside the chat. \
            For line and bar charts, every series must use 'values' (numbers aligned by position with x_axis.data) \
            and must not use 'points'. For scatter charts, every series must use 'points' ({x, y} numbers) \
            and must not use 'values'. \
            Bar charts always start from 0, so axis 'min'/'max' are not allowed for bar charts. \
            For line and bar charts the X axis is categorical: x_axis only supports 'title' and 'data', \
            so x_axis 'min'/'max' and log scale are not allowed; use y_axis for range and log scale. \
            Axis 'data' labels are only allowed on x_axis for line and bar charts. \
            At most \(ChartData.maxSeries) series, and at most \(ChartData.maxPoints) values/points per series. \
            The chart is rendered for the user directly; you don't need to repeat the raw data in your reply.
            """,
        schema: .input([
            "style": .field("string", "Chart type.", options: ["line", "bar", "scatter"]),
            "title": .field("string", "Chart title, shown at the top."), "x_axis": axis, "y_axis": axis,
            "series": .field("array", "One or more data series (1-\(ChartData.maxSeries)).", items: .input([
                "name": .field("string", "Series name; used for the legend when there are multiple series."),
                "color": .field("string", "Hex color such as '#FF8800' or '#F80'. Some clients may ignore it."),
                "values": .field("array", "1D data for line/bar charts, aligned by position with x_axis.data.",
                                 items: ["type": "number"]),
                "points": .field("array", "2D data points for scatter charts.", items: .input(
                    ["x": ["type": "number"], "y": ["type": "number"]], required: ["x", "y"]
                )),
            ])),
        ], required: ["style", "series"])
    ) { input in
        do {
            _ = try ChartData(input)
            return .result(["success": true, "message": "Chart displayed to the user."])
        } catch { return .failure("INVALID_CHART", error.localizedDescription) }
    }
}

/// A checked chart from the chart tool's input
public struct ChartData: Sendable, Hashable {
    static let maxSeries = 12
    static let maxPoints = 2000

    public enum Style: String, Sendable { case line, bar, scatter }
    public struct Axis: Sendable, Hashable {
        public var title: String?
        public var labels: [String]?
        public var min: Double?
        public var max: Double?
        public var isLog = false
    }
    public struct Point: Sendable, Hashable { public var x: Double; public var y: Double }
    public struct Series: Sendable, Hashable {
        public var name: String
        public var color: String?
        /// Line and bar values have their position as x
        public var points: [Point]
    }

    public var style: Style
    public var title: String?
    public var x: Axis
    public var y: Axis
    public var series: [Series]

    public init(_ json: JSON) throws {
        func check(_ condition: Bool, _ message: String) throws { if !condition { throw APIError(message) } }
        guard let style = Style(rawValue: json["style"].string ?? "") else { throw APIError("style must be one of line, bar, scatter") }
        self.style = style
        title = json["title"].string?.nonBlank

        func axis(_ name: String) throws -> Axis {
            let json = json[name]
            try check(json.isNull || json.object != nil, "\(name) must be an object")
            var axis = Axis(title: json["title"].string?.nonBlank)
            let bounded = !json["min"].isNull || !json["max"].isNull
            axis.isLog = json["scale"].string == "log"
            if name == "x_axis", style != .scatter {
                try check(
                    !bounded && !axis.isLog,
                    "x_axis.min/max and log scale are not supported for \(style.rawValue) charts (the X axis is categorical); "
                        + "use y_axis for range and log scale"
                )
            }
            try check(!(style == .bar && bounded), "\(name).min/max are not supported for bar charts (bars always start from 0)")
            for key in ["min", "max"] { try check(json[key].isNull || json[key].double != nil, "\(name).\(key) must be a number") }
            axis.min = json["min"].double
            axis.max = json["max"].double
            if let min = axis.min, let max = axis.max { try check(min < max, "\(name).min must be less than \(name).max") }
            try check(json["scale"].isNull || ["linear", "log"].contains(json["scale"].string), "\(name).scale must be one of linear, log")
            if axis.isLog, let min = axis.min { try check(min > 0, "\(name).min must be > 0 on a log scale") }
            if !json["data"].isNull {
                try check(name == "x_axis", "y_axis.data is not supported; category labels belong to x_axis.data")
                try check(style != .scatter, "x_axis.data is not supported for scatter charts (the X axis is numeric); use points[].x")
                let labels = (json["data"].array ?? []).compactMap(\.string)
                try check(json["data"].array?.count == labels.count, "\(name).data must be an array of strings")
                axis.labels = labels
            }
            return axis
        }
        x = try axis("x_axis")
        y = try axis("y_axis")

        let list = json["series"].array ?? []
        try check(!list.isEmpty, "series must be a non-empty array")
        try check(list.count <= Self.maxSeries, "series can contain at most \(Self.maxSeries) items")
        series = []
        for (i, item) in list.enumerated() {
            let name = "series[\(i)]"
            try check(item.object != nil, "\(name) must be an object")
            let color = item["color"].string
            try check(item["color"].isNull || color?.wholeMatch(of: /#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})/) != nil,
                      "\(name).color must be a hex color like '#F80' or '#FF8800'")
            let (key, other) = style == .scatter ? ("points", "values") : ("values", "points")
            try check(item[other].isNull, "\(name) must not use '\(other)' for \(style.rawValue) charts; use '\(key)'")
            guard let values = item[key].array else { throw APIError("\(name).\(key) is required for \(style.rawValue) charts") }
            try check(values.count <= Self.maxPoints, "\(name).\(key) can contain at most \(Self.maxPoints) items")
            var points: [Point] = []
            for (j, value) in values.enumerated() {
                let point: Point
                if style == .scatter {
                    guard let px = value["x"].double, let py = value["y"].double else {
                        throw APIError("\(name).points[\(j)] must have numeric x and y")
                    }
                    try check(!x.isLog || px > 0, "\(name).points[\(j)].x must be > 0 on a log x_axis")
                    point = Point(x: px, y: py)
                } else {
                    guard let number = value.double else { throw APIError("\(name).values[\(j)] must be a number") }
                    point = Point(x: Double(j), y: number)
                }
                try check(!y.isLog || point.y > 0, "\(name).\(key)[\(j)] must be > 0 on a log y_axis")
                points.append(point)
            }
            if let labels = x.labels {
                try check(labels.count == points.count, "\(name).values has \(points.count) items but x_axis.data has \(labels.count)")
            }
            series.append(Series(name: item["name"].string?.nonBlank ?? "Series \(i + 1)", color: color, points: points))
        }
    }
}

/// The questions of an ask-user call
public struct Question: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case text, single, multi }
    public var id: String
    public var text: String
    public var options: [String]
    public var kind: Kind

    public static func list(_ input: JSON) -> [Question] {
        (input["questions"].array ?? []).enumerated().map { index, item in
            Question(
                id: item["id"].content ?? String(index), text: item["question"].string ?? "",
                options: (item["options"].array ?? []).compactMap(\.content),
                kind: Kind(rawValue: item["selection_type"].string ?? "") ?? .text
            )
        }
    }
}
