import EventKit
import ImageIO
import JavaScriptCore
import PDFKit
import UIKit
import UniformTypeIdentifiers
import ZuChatCore

extension Device {
    /// What the tools need from the iPhone
    static var phone: Device {
        var device = Device()
        var name = utsname()
        uname(&name)
        let model = withUnsafeBytes(of: &name.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        device.placeholders = Placeholders(systemVersion: "iOS \(UIDevice.current.systemVersion)", device: "Apple \(model)")
        device.readClipboard = { await MainActor.run { UIPasteboard.general.string ?? "" } }
        device.writeClipboard = { text in await MainActor.run { UIPasteboard.general.string = text } }
        device.javaScript = { await ScriptEngine.run($0) }
        device.events = { try await Calendars.events(from: $0, to: $1) }
        device.addEvent = { try await Calendars.add($0) }
        device.media = { Pictures.media($0) }
        device.pdfText = { url in PDFDocument(url: url)?.string }
        device.title = { try await AppleModel.title($0) }
        return device
    }
}

/// Runs the scripts an assistant writes, apart from the app, for at most ten seconds
nonisolated enum ScriptEngine {
    static func run(_ code: String) async -> JSON {
        await withCheckedContinuation { done in
            let finished = Once(done)
            let thread = Thread {
                finished.end(evaluate(code))
            }
            thread.stackSize = 4 << 20
            thread.start()
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                finished.end(["error": "The script took longer than 10 seconds"])
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done: CheckedContinuation<JSON, Never>?
        init(_ done: CheckedContinuation<JSON, Never>) { self.done = done }
        func end(_ result: JSON) {
            lock.lock()
            defer { lock.unlock() }
            done?.resume(returning: result)
            done = nil
        }
    }

    private final class Lines { var lines: [String] = [] }

    private static func evaluate(_ code: String) -> JSON {
        guard let context = JSContext() else { return ["error": "JavaScript is not available"] }
        limit(context)
        let log = Lines()
        let write: @convention(block) () -> Void = {
            let values = (JSContext.currentArguments() as? [JSValue]) ?? []
            log.lines.append(values.map(text).joined(separator: " "))
        }
        let console = JSValue(newObjectIn: context)
        for name in ["log", "info", "warn", "error", "debug"] { console?.setObject(write, forKeyedSubscript: name as NSString) }
        context.setObject(console, forKeyedSubscript: "console" as NSString)
        var failure: String?
        context.exceptionHandler = { _, error in failure = error?.toString() ?? "Unknown error" }
        let value = context.evaluateScript(code)
        var result: [String: JSON] = [:]
        if let failure { result["error"] = .string(failure) } else { result["result"] = .string(value.map(text) ?? "undefined") }
        if !log.lines.isEmpty { result["logs"] = .array(log.lines.map(JSON.string)) }
        return .object(result)
    }

    private static func text(_ value: JSValue) -> String {
        if value.isObject, !value.hasProperty("call"), let json = value.context.objectForKeyedSubscript("JSON")?.invokeMethod("stringify", withArguments: [value]),
           json.isString { return json.toString() }
        return value.toString() ?? ""
    }

    /// Ends endless loops. The function is part of JavaScriptCore but not of its Swift interface; without it only the wait ends.
    private static func limit(_ context: JSContext) {
        typealias Limit = @convention(c) (JSContextGroupRef?, Double, UnsafeRawPointer?, UnsafeRawPointer?) -> Void
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit") else { return }
        unsafeBitCast(symbol, to: Limit.self)(JSContextGetGroup(context.jsGlobalContextRef), 10, nil, nil)
    }
}

nonisolated enum Calendars {
    nonisolated(unsafe) private static let store = EKEventStore()

    static func allowed() async -> Bool { (try? await store.requestFullAccessToEvents()) ?? false }

    /// nil without permission
    static func events(from start: Date, to end: Date) async throws -> [CalendarEvent]? {
        guard await allowed() else { return nil }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).map {
            CalendarEvent(
                id: $0.eventIdentifier ?? "", title: $0.title ?? "", notes: $0.notes ?? "", location: $0.location ?? "",
                start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay, calendar: $0.calendar?.title ?? ""
            )
        }
    }

    static func add(_ event: CalendarEvent) async throws -> String? {
        guard await allowed() else { return nil }
        let new = EKEvent(eventStore: store)
        new.title = event.title
        new.notes = event.notes.nonBlank
        new.location = event.location.nonBlank
        new.startDate = event.start
        new.endDate = event.end
        new.isAllDay = event.isAllDay
        new.calendar = store.defaultCalendarForNewEvents
        try store.save(new, span: .thisEvent)
        return new.eventIdentifier
    }
}

nonisolated enum Pictures {
    /// Providers refuse or shrink larger pictures
    static let largestArea = 4_000_000.0, longestSide = 8000.0

    static func media(_ url: URL) -> Media? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(source) as String? else {
            // Video, audio and documents go as they are
            return (try? Data(contentsOf: url)).map { Media(mime: Files.mime(url.pathExtension), base64: $0.base64EncodedString()) }
        }
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = info?[kCGImagePropertyPixelWidth] as? Double ?? 0, height = info?[kCGImagePropertyPixelHeight] as? Double ?? 0
        let isTurned = (info?[kCGImagePropertyOrientation] as? Int ?? 1) != 1
        let fits = width * height <= largestArea && max(width, height) <= longestSide
        let format = UTType(type)
        if format == .gif || (fits && !isTurned && [.jpeg, .png, .webP].contains(format)) {
            return (try? Data(contentsOf: url)).map { Media(mime: format?.preferredMIMEType ?? "image/jpeg", base64: $0.base64EncodedString()) }
        }
        let scale = min(1, (largestArea / max(width * height, 1)).squareRoot(), longestSide / max(width, height, 1))
        guard let image = thumbnail(source, side: (max(width, height) * scale).rounded(.down)) else { return nil }
        return jpeg(image).map { Media(mime: "image/jpeg", base64: $0.base64EncodedString()) }
    }

    static func thumbnail(_ source: CGImageSource, side: Double) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(side, 1),
        ] as CFDictionary)
    }

    static func thumbnail(_ url: URL, side: Double) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return thumbnail(source, side: side).map { UIImage(cgImage: $0) }
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(output) ? data as Data : nil
    }
}
