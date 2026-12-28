import SwiftUI
import WebKit
import ZuChatCore

/// Shows a page of HTML made by a model. It cannot reach the app.
struct WebPage: View {
    @Environment(\.dismiss) private var dismiss
    let html: String
    let title: String

    var body: some View {
        NavigationStack {
            WebFrame(html: html, scripts: [])
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }
}

struct WebFrame: UIViewRepresentable {
    let html: String
    let scripts: [String]
    var isStill = false
    var onMessage: (Any) -> Void = { _ in }
    var onMade: (WKWebView) -> Void = { _ in }

    func makeCoordinator() -> Listener { Listener() }

    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        for script in scripts {
            setup.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        setup.userContentController.add(context.coordinator, name: "app")
        let view = WKWebView(frame: .zero, configuration: setup)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = !isStill
        view.navigationDelegate = context.coordinator
        onMade(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onMessage = onMessage
        if context.coordinator.html != html {
            context.coordinator.html = html
            view.loadHTMLString(html, baseURL: nil)
        }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Listener) {
        view.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    final class Listener: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var html: String?
        var onMessage: (Any) -> Void = { _ in }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { onMessage(message.body) }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, let url = action.request.url else { return .allow }
            await UIApplication.shared.open(url)
            return .cancel
        }
    }
}

struct MermaidView: View {
    @Environment(\.theme) private var theme
    let code: String
    @State private var ratio: Double?
    @State private var error: String?
    @State private var isLarge = false

    private static let library = Bundle.main.url(forResource: "mermaid.min", withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        if let error {
            VStack(alignment: .leading, spacing: 6) {
                CodeBlock(code: code, language: "mermaid")
                Text(error).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                WebFrame(html: page(fits: true), scripts: [Self.library, Self.start], isStill: true, onMessage: received)
                    .aspectRatio(1 / (ratio ?? 0.5), contentMode: .fit)
                    .opacity(ratio == nil ? 0 : 1)
                    .overlay { if ratio == nil { ProgressView() } }
                    .allowsHitTesting(false)
                Button("Preview", systemImage: "arrow.up.left.and.arrow.down.right") { isLarge = true }
                    .labelStyle(.iconOnly)
                    .font(.footnote)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .padding(8)
            }
            .contentShape(.rect)
            .onTapGesture { isLarge = true }
            .background(theme.code, in: .rect(cornerRadius: Corner.block))
            .accessibilityLabel("Diagram")
            .fullScreenCover(isPresented: $isLarge) { LargeDiagram(html: page(fits: false), scripts: [Self.library, Self.start]) }
        }
    }

    private func received(_ message: Any) {
        guard let message = message as? [String: Any] else { return }
        if let text = message["error"] as? String { error = text }
        if let width = message["width"] as? Double, let height = message["height"] as? Double, width > 0 { ratio = min(max(height / width, 0.15), 2.5) }
    }

    private static let start = """
        mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', theme: document.body.dataset.theme, fontFamily: '-apple-system' });
        mermaid.render('diagram', document.getElementById('code').textContent).then(({ svg }) => {
            const box = document.getElementById('box');
            box.innerHTML = svg;
            const size = box.querySelector('svg').viewBox.baseVal;
            window.webkit.messageHandlers.app.postMessage({ width: size.width + 24, height: size.height + 24 });
        }).catch(e => window.webkit.messageHandlers.app.postMessage({ error: String(e.message || e) }));
        """

    private func page(fits: Bool) -> String {
        let escaped = code.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        let view = fits ? "width=device-width, initial-scale=1" : "width=device-width, initial-scale=1, maximum-scale=12"
        return """
            <!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="\(view)">
            <style>body { margin: 0; background: transparent } #box { padding: 12px } svg { width: 100%; height: auto; max-width: none !important }</style>
            </head><body data-theme="\(theme.isDark ? "dark" : "neutral")"><div id="box"></div><pre id="code" hidden>\(escaped)</pre></body></html>
            """
    }
}

private struct LargeDiagram: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    let html: String
    let scripts: [String]
    @State private var frame: WKWebView?
    @State private var picture: SharedPicture?

    var body: some View {
        NavigationStack {
            WebFrame(html: html, scripts: scripts, onMade: { view in Task { frame = view } })
                .background(theme.background)
                .navigationTitle("Preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Close", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Export", systemImage: "square.and.arrow.up") {
                            Task { picture = (try? await frame?.takeSnapshot(configuration: nil)).map(SharedPicture.init) }
                        }
                    }
                }
        }
        .sheet(item: $picture) { ShareSheet(items: [$0.image]).presentationDetents([.medium, .large]) }
    }
}

struct SharedPicture: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
