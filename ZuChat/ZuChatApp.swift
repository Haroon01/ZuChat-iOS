import SwiftUI
import ZuChatCore

@main struct ZuChatApp: App {
    @State private var launch = Launch()

    var body: some Scene {
        WindowGroup {
            switch launch.state {
            case .running(let model): RootView().environment(model).environment(model.engine)
            case .safeMode(let report): SafeModeView(report: report) { launch.enter() }
            }
        }
    }
}

/// Decides between the app and safe mode
@MainActor @Observable final class Launch {
    enum State { case running(AppModel), safeMode(String) }
    private(set) var state: State

    static let folder = URL.applicationSupportDirectory.appending(path: "ZuChat")

    init() {
        #if DEBUG
        if CommandLine.arguments.contains("--safe") {
            state = .safeMode("A made-up report for the tests")
            return
        }
        #endif
        if let report = CrashReport.start() {
            state = .safeMode(report)
        } else {
            state = Self.start()
        }
    }

    func enter() { state = Self.start() }

    private static func start() -> State {
        do {
            #if DEBUG
            if let demo = try Demo.start() { return .running(demo) }
            #endif
            return .running(AppModel(try Engine(store: Store(folder), device: .phone)))
        } catch {
            return .safeMode(error.localizedDescription)
        }
    }
}
