import SafariServices
import SwiftUI

/// Every web page opens in a sheet of the app: links in chats, and those of the settings. `ThemeReader` gives it to all views.
@MainActor enum WebSheet {
    /// For `openURL` and `Link`
    static let action = OpenURLAction { answer($0) }
    /// After a page was closed: credit could have been bought there
    static var onClose: @MainActor () -> Void = {}
    private static let closing = Closing()
    private static weak var shown: SFSafariViewController?

    /// What is not a web page is opened by iOS
    static func answer(_ url: URL) -> OpenURLAction.Result { show(url) ? .handled : .systemAction }

    static func open(_ url: URL) { if !show(url) { UIApplication.shared.open(url) } }

    /// Nothing else may be given to the sheet, or it ends the app
    private static func page(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true), let scheme = parts.scheme?.lowercased(),
              ["http", "https"].contains(scheme), parts.host?.isEmpty == false else { return nil }
        parts.scheme = scheme
        return parts.url
    }

    private static func show(_ url: URL) -> Bool {
        guard let page = page(url) else { return false }
        // Tapped twice
        if let shown, shown.presentingViewController != nil, !shown.isBeingDismissed { return true }
        // The curtain is a window of its own, above this one and so above the sheet
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard var top = windows.first(where: { $0.windowLevel == .normal && !$0.isHidden })?.rootViewController else { return false }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let sheet = SFSafariViewController(url: page)
        // By itself it comes from the side, over the whole screen
        sheet.modalPresentationStyle = .pageSheet
        sheet.overrideUserInterfaceStyle = top.traitCollection.userInterfaceStyle
        sheet.delegate = closing
        top.present(sheet, animated: true)
        sheet.presentationController?.delegate = closing
        shown = sheet
        #if DEBUG
        Demo.step("opens \(page.absoluteString)", in: "web.txt")
        #endif
        return true
    }

    /// It belongs to a chat that is not on screen any more
    static func close() {
        guard let shown, shown.presentingViewController != nil else { return }
        shown.dismiss(animated: true)
        closed()
    }

    private static func closed() {
        shown = nil
        #if DEBUG
        Demo.step("closes", in: "web.txt")
        #endif
        onClose()
    }

    /// Done, or pulled down
    private final class Closing: NSObject, SFSafariViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { if controller === shown { closed() } }
        func presentationControllerDidDismiss(_ controller: UIPresentationController) { if controller.presentedViewController === shown { closed() } }
    }
}
