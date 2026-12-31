import BackgroundTasks
import UIKit
import UserNotifications
import ZuChatCore

/// Keeps replies going when the app is left, and tells when they are done
@MainActor final class BackgroundReplies: NSObject, UNUserNotificationCenterDelegate {
    private let engine: Engine
    var onOpen: (ID) -> Void = { _ in }
    var onEnd: (Session, _ failed: Bool) -> Void = { _, _ in }
    private var running: Set<ID> = []
    private var assertion = UIBackgroundTaskIdentifier.invalid
    private var task: BGContinuedProcessingTask?
    private var canContinue = false
    private static let identifier = (Bundle.main.bundleIdentifier ?? "com.hrn.zuchat") + ".reply"

    init(_ engine: Engine) {
        self.engine = engine
        super.init()
        UNUserNotificationCenter.current().delegate = self
        engine.onStart = { [weak self] in self?.started($0) }
        engine.onProgress = { [weak self] in self?.progressed($0) }
        engine.onEnd = { [weak self] in self?.ended($0, failed: $1) }
        // SideStore adds to the app's identifier, which the list of allowed tasks covers with a *. Without this only the short way below works
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        if allowed.contains(where: { $0 == Self.identifier || $0.hasSuffix("*") && Self.identifier.hasPrefix($0.dropLast()) }) {
            canContinue = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { [weak self] task in
                MainActor.assumeIsolated { self?.begin(task) }
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(left), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(entered), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    private func started(_ session: Session) {
        UIApplication.shared.isIdleTimerDisabled = true
        running.insert(session.id)
        // iOS shows a progress card for these, so only replies that take a while ask for it
        guard canContinue, task == nil else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: Self.identifier, title: "ZuChat", subtitle: "Writing a reply")
        request.strategy = .fail
        Task {
            try? await Task.sleep(for: .seconds(4))
            if running.contains(session.id), task == nil, UIApplication.shared.applicationState == .active {
                try? BGTaskScheduler.shared.submit(request)
            }
        }
    }

    private func begin(_ task: BGTask) {
        guard let task = task as? BGContinuedProcessingTask, !running.isEmpty else { return task.setTaskCompleted(success: true) }
        self.task = task
        task.progress.totalUnitCount = 1000
        task.expirationHandler = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // Stopped by the user on the progress card, or by iOS
                    guard let self else { return }
                    for id in self.running { self.engine.sessions[id].map(self.engine.stop) }
                    self.finish(success: false)
                }
            }
        }
    }

    private func progressed(_ session: Session) {
        guard let task else { return }
        // The length of a reply is unknown. Moving on shows iOS that the work is alive.
        let progress = task.progress
        progress.completedUnitCount += max(1, (progress.totalUnitCount - progress.completedUnitCount) / 400)
    }

    private func finish(success: Bool) {
        task?.setTaskCompleted(success: success)
        task = nil
    }

    private func ended(_ session: Session, failed: Bool) {
        running.remove(session.id)
        onEnd(session, failed)
        if running.isEmpty {
            UIApplication.shared.isIdleTimerDisabled = false
            finish(success: true)
        }
        if engine.settings.display.notifies, UIApplication.shared.applicationState != .active { notify(session, failed) }
        if running.isEmpty { release() }
    }

    private func notify(_ session: Session, _ failed: Bool) {
        let content = UNMutableNotificationContent()
        // Nothing from the chat, not even its title, as others may see the screen
        content.title = "ZuChat"
        content.body = failed ? "The reply failed" : session.chat.isAwaitingApproval ? "Waiting for your answer" : "Reply finished"
        content.sound = .default
        content.userInfo = ["chat": session.id]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: session.id, content: content, trigger: nil))
    }

    // MARK: Leaving the app

    @objc private func left() {
        engine.saveAll()
        guard !running.isEmpty, assertion == .invalid else { return }
        // About half a minute, also when there is no longer task
        assertion = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated {
                self?.engine.saveAll()
                self?.release()
            }
        }
    }

    @objc private func entered() {
        release()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func release() {
        guard assertion != .invalid else { return }
        UIApplication.shared.endBackgroundTask(assertion)
        assertion = .invalid
    }

    static func askForNotifications() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["chat"] as? String else { return }
        await MainActor.run { onOpen(id) }
    }
}
