import Foundation

/// Keeps what is known about a crash, so that the next launch can offer safe mode
enum CrashReport {
    nonisolated private static let file = URL.cachesDirectory.appending(path: "crash.txt")
    /// The path as bytes: nothing may be allocated while crashing
    nonisolated(unsafe) private static var path: UnsafeMutablePointer<CChar>?

    /// The report of the last launch if it crashed. Watches for crashes from now on.
    static func start() -> String? {
        let report = try? String(contentsOf: file, encoding: .utf8)
        try? FileManager.default.removeItem(at: file)
        let launches = UserDefaults.standard.integer(forKey: "unfinishedLaunches")
        UserDefaults.standard.set(launches + 1, forKey: "unfinishedLaunches")
        Task {
            try? await Task.sleep(for: .seconds(8))
            settled()
        }
        path = strdup(file.path)
        NSSetUncaughtExceptionHandler { exception in
            let text = "\(exception.name.rawValue): \(exception.reason ?? "")\n" + exception.callStackSymbols.joined(separator: "\n")
            try? text.write(to: CrashReport.file, atomically: true, encoding: .utf8)
        }
        for number in [SIGTRAP, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE] {
            signal(number) { number in
                // An exception has already written its own report
                if let path = CrashReport.path, access(path, F_OK) != 0 {
                    let output = open(path, O_CREAT | O_WRONLY, 0o600)
                    var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 64)
                    backtrace_symbols_fd(&frames, backtrace(&frames, 64), output)
                    close(output)
                }
                signal(number, SIG_DFL)
                raise(number)
            }
        }
        if let report, !report.isEmpty { return report }
        // Ended by iOS twice before it got going, for example for using too much memory
        return launches >= 2 ? "The app was closed during its last launches." : nil
    }

    /// The launch went well
    static func settled() { UserDefaults.standard.set(0, forKey: "unfinishedLaunches") }
}
