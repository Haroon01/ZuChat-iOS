import AVFoundation
import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers
import ZuChatCore

enum AttachmentSource { case camera, photos, videos, audio, files }

/// The system's pickers, which copy what was chosen into the app's files
struct AttachmentPickers: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Binding var source: AttachmentSource?
    let onPick: ([Part]) -> Void
    @State private var picked: [PhotosPickerItem] = []
    /// Kept while the picker closes, which clears `source`
    @State private var picksVideos = false
    @State private var picksAudio = false

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: shows(.photos, .videos), selection: $picked, maxSelectionCount: 20, matching: picksVideos ? .videos : .images)
            .fileImporter(isPresented: shows(.audio, .files), allowedContentTypes: picksAudio ? [.audio] : [.item], allowsMultipleSelection: true) { result in
                guard let urls = try? result.get() else { return }
                Task { await copy(urls) }
            }
            .fullScreenCover(isPresented: shows(.camera)) {
                Camera { image in
                    source = nil
                    if let data = image?.jpegData(compressionQuality: 0.9), let url = try? engine.store.files.save(data, extension: "jpg") { onPick([.image(url)]) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: source) {
                if let source {
                    picksVideos = source == .videos
                    picksAudio = source == .audio
                }
                if source == .camera, !UIImagePickerController.isSourceTypeAvailable(.camera) {
                    source = nil
                    app.say("No camera is available")
                }
            }
            .onChange(of: picked) {
                guard !picked.isEmpty else { return }
                let items = picked
                picked = []
                Task { await load(items) }
            }
    }

    private func shows(_ sources: AttachmentSource...) -> Binding<Bool> {
        Binding { source.map(sources.contains) ?? false } set: { if !$0, source.map(sources.contains) == true { source = nil } }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        let files = engine.store.files
        var parts: [Part] = []
        for item in items {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                if let movie = try? await item.loadTransferable(type: Movie.self), let url = try? files.add(movie.url) {
                    parts.append(Part(.video(url)))
                    try? FileManager.default.removeItem(at: movie.url)
                }
            } else if let data = try? await item.loadTransferable(type: Data.self) {
                let type = item.supportedContentTypes.first { $0.conforms(to: .image) }
                if let url = try? files.save(data, extension: type?.preferredFilenameExtension ?? "jpg") { parts.append(.image(url)) }
            }
        }
        if parts.count < items.count { app.say("Some items could not be loaded") }
        onPick(parts)
    }

    private func copy(_ urls: [URL]) async {
        let files = engine.store.files, provider = engine.settings.model(of: app.session.chat).flatMap(engine.settings.provider)
        let hears = provider?.kind == .google || provider?.host == "openrouter.ai"
        let (parts, refused) = await Task.detached { () -> ([Part], [String]) in
            var parts: [Part] = [], refused: [String] = []
            for url in urls {
                let isOpen = url.startAccessingSecurityScopedResource()
                defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
                let type = UTType(filenameExtension: url.pathExtension) ?? .data, name = url.lastPathComponent
                let isImage = type.conforms(to: .image), isMedia = hears && (type.conforms(to: .audio) || type.conforms(to: .movie))
                guard isImage || isMedia || Self.isReadable(url, type), let saved = try? files.add(url) else {
                    refused.append(name)
                    continue
                }
                parts.append(isImage ? .image(saved) : isMedia ? Part(type.conforms(to: .audio) ? .audio(saved) : .video(saved)) : Part(.document(url: saved, name: name, mime: Files.mime(url.pathExtension))))
            }
            return (parts, refused)
        }.value
        if !refused.isEmpty { app.say("Unsupported file type: \(refused.joined(separator: ", "))") }
        onPick(parts)
    }

    /// Documents the app can turn into text, and anything that is text already
    nonisolated private static func isReadable(_ url: URL, _ type: UTType) -> Bool {
        if ["pdf", "docx", "pptx", "epub"].contains(url.pathExtension.lowercased()) || type.conforms(to: .text) { return true }
        guard let file = try? FileHandle(forReadingFrom: url), let start = try? file.read(upToCount: 4096) else { return false }
        try? file.close()
        return !start.contains(0) && (String(data: start, encoding: .utf8) != nil || String(data: start.dropLast(3), encoding: .utf8) != nil)
    }
}

private struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory.appending(path: "\(newID()).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Movie(url: copy)
        }
    }
}

private struct Camera: UIViewControllerRepresentable {
    let onEnd: (UIImage?) -> Void

    func makeCoordinator() -> Listener { Listener(onEnd) }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    final class Listener: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onEnd: (UIImage?) -> Void
        init(_ onEnd: @escaping (UIImage?) -> Void) { self.onEnd = onEnd }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onEnd(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onEnd(nil) }
    }
}

/// Shows a file with the system's viewer
struct QuickLook: UIViewControllerRepresentable {
    let url: URL
    let name: String

    func makeCoordinator() -> Item { Item(url, name) }
    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
    func makeUIViewController(context: Context) -> UINavigationController {
        let preview = QLPreviewController()
        preview.dataSource = context.coordinator
        return UINavigationController(rootViewController: preview)
    }

    final class Item: NSObject, QLPreviewControllerDataSource, QLPreviewItem {
        let previewItemURL: URL?
        let previewItemTitle: String?
        init(_ url: URL, _ name: String) { (previewItemURL, previewItemTitle) = (url, name) }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { self }
    }
}
