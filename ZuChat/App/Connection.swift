import Foundation
import Network
import Observation

/// Whether the iPhone has a way to the internet
@MainActor @Observable final class Connection {
    private(set) var isOnline = true

    init() {
        #if DEBUG
        // Without a connection until a test says otherwise
        if CommandLine.arguments.contains("--unconnected") {
            isOnline = false
            let sign = (ProcessInfo.processInfo.environment["ZUCHAT_OUT"] ?? "") + "/online.txt"
            Task {
                while !FileManager.default.fileExists(atPath: sign) { try? await Task.sleep(for: .milliseconds(300)) }
                isOnline = true
            }
            return
        }
        #endif
        Task { [weak self] in
            for await path in NWPathMonitor() {
                let isOnline = path.status != .unsatisfied
                if self?.isOnline != isOnline { self?.isOnline = isOnline }
            }
        }
    }
}
