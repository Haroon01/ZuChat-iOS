import SwiftUI
import ZuChatCore

/// A picture in a chat, which opens large
struct PictureTile: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let url: String
    var title = ""
    var side: Double?
    var corner = Corner.block
    @State private var image: UIImage?
    @State private var hasFailed = false
    @State private var isLarge = false

    var body: some View {
        Group {
            if let image = image ?? PictureLoader.cached(url, side: side.map { $0 * 3 }) {
                Button { isLarge = true } label: {
                    if let side {
                        Image(uiImage: image).resizable().scaledToFill().frame(width: side, height: side)
                    } else {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 420)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title.nonBlank ?? "Picture")
            } else if hasFailed {
                Label(title.nonBlank ?? "Picture not found", systemImage: "photo").font(.footnote).foregroundStyle(.secondary).padding(16).background(theme.code)
            } else {
                ZStack { theme.code; ProgressView() }.frame(width: side ?? 200, height: side ?? 150)
            }
        }
        .clipShape(.rect(cornerRadius: corner))
        .task(id: url) {
            guard !url.isEmpty else { return }
            image = await PictureLoader.load(url, engine.store.files, side: side.map { $0 * 3 })
            hasFailed = image == nil
        }
        .fullScreenCover(isPresented: $isLarge) { LargePicture(url: url) }
    }
}

struct LargePicture: View {
    @Environment(Engine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    let url: String
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image { Zoomable(image: image).ignoresSafeArea() } else { ProgressView().tint(.white) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close", systemImage: "xmark") { dismiss() } }
                if let image {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: Image(uiImage: image), preview: SharePreview("Picture", image: Image(uiImage: image)))
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { image = await PictureLoader.load(url, engine.store.files) }
    }
}

private struct Zoomable: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Holder { Holder(UIImageView(image: image)) }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        let picture = context.coordinator.picture
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 6
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        picture.contentMode = .scaleAspectFit
        picture.isUserInteractionEnabled = true
        picture.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(picture)
        NSLayoutConstraint.activate([
            picture.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            picture.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            picture.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            picture.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            picture.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            picture.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Holder.tapped))
        tap.numberOfTapsRequired = 2
        picture.addGestureRecognizer(tap)
        return scroll
    }

    func updateUIView(_ view: UIScrollView, context: Context) {}

    final class Holder: NSObject, UIScrollViewDelegate {
        let picture: UIImageView
        init(_ picture: UIImageView) { self.picture = picture }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let scroll = picture.superview as? UIScrollView else { return }
            if scroll.zoomScale > 1 { return scroll.setZoomScale(1, animated: true) }
            let point = tap.location(in: picture), size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
            scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
