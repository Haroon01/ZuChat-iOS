import CryptoKit
import PhotosUI
import SwiftUI
import ZuChatCore

struct AvatarView: View {
    @Environment(Engine.self) private var engine
    let name: String
    let avatar: Avatar
    var size = 36.0

    var body: some View {
        Group {
            switch avatar {
            case .none: gradient
            case .emoji(let emoji):
                Text(emoji)
                    .font(.system(size: size * 0.6))
                    .frame(width: size, height: size)
                    .background(.quaternary)
            case .image(let url): RemotePicture(url: url, side: size) { gradient }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }

    private var gradient: some View {
        // The same colours as on Android
        let sum = Insecure.SHA1.hash(data: Data((name.nonBlank ?? "?").utf8)).reduce(0) { $0 + Int($1) }
        let hue = Double(sum % 360) / 360
        return LinearGradient(colors: [Self.color(hue), Self.color((hue + 1 / 3).truncatingRemainder(dividingBy: 1))], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// HSL with 65% saturation and 55% lightness
    private static func color(_ hue: Double) -> Color {
        let light = 0.55, saturation = 0.65, value = light + saturation * min(light, 1 - light)
        return Color(hue: hue, saturation: 2 * (1 - light / value), brightness: value)
    }
}

/// A picture from the app's files or the internet
struct RemotePicture<Placeholder: View>: View {
    @Environment(Engine.self) private var engine
    let url: String
    var side: Double?
    @ViewBuilder var placeholder: Placeholder
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { placeholder }
        }
        .task(id: url) { image = await PictureLoader.load(url, engine.store.files, side: side.map { $0 * 3 }) }
    }
}

enum PictureLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 120 << 20
        return cache
    }()

    static func cached(_ url: String, side: Double? = nil) -> UIImage? { cache.object(forKey: key(url, side)) }

    private static func key(_ url: String, _ side: Double?) -> NSString { "\(Int(side ?? 0)) \(url)" as NSString }

    static func load(_ url: String, _ files: Files, side: Double? = nil) async -> UIImage? {
        if let image = cached(url, side: side) { return image }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let data = await data(url, files), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return Pictures.thumbnail(source, side: side ?? 2400).map { UIImage(cgImage: $0) }
        }.value
        if let image { cache.setObject(image, forKey: key(url, side), cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)) }
        return image
    }

    nonisolated static func data(_ url: String, _ files: Files) async -> Data? {
        if let file = files.locate(url) { return try? Data(contentsOf: file) }
        if let media = Media(dataURL: url) { return Data(base64Encoded: media.base64) }
        guard let link = URL(string: url), link.scheme?.hasPrefix("http") == true else { return nil }
        return try? await URLSession.shared.data(from: link).0
    }
}

/// The logo of a model's or provider's maker
struct ModelIcon: View {
    @Environment(\.theme) private var theme
    let name: String
    var size = 24.0

    var body: some View {
        if let icon = Self.icon(name) {
            Image("Models/\(icon)").resizable().scaledToFit().frame(width: size, height: size).foregroundStyle(.primary)
        } else {
            Text(name.first.map { String($0).uppercased() } ?? "?")
                .font(.system(size: size * 0.55, weight: .semibold))
                .frame(width: size, height: size)
                .background(theme.fill, in: .circle)
        }
    }

    private static var found: [String: String?] = [:]

    static func icon(_ name: String) -> String? {
        if let icon = found[name] { return icon }
        let lower = name.lowercased()
        let icon = patterns.first { lower.range(of: $0.0, options: .regularExpression) != nil }?.1
        found[name] = icon
        return icon
    }

    private static let patterns: [(String, String)] = [
        (#"(gpt|openai|o\d)"#, "openai"),
        (#"(gemini|nano-banana)"#, "gemini"),
        (#"google"#, "google"),
        (#"claude"#, "claude"),
        (#"anthropic"#, "anthropic"),
        (#"deepseek"#, "deepseek"),
        (#"grok"#, "xai"),
        (#"qwen|qwq|qvq|happywan|\bwanx?[\d-]"#, "qwen"),
        (#"doubao|\u8C46\u5305|\u706B\u5C71|volcengine"#, "doubao"),
        (#"openrouter"#, "openrouter"),
        (#"zhipu|\u667A\u8C31|glm"#, "zhipu"),
        (#"mistral"#, "mistral"),
        (#"meta\b|(?<!o)llama|muse"#, "meta"),
        (#"hunyuan|tencent|\bhy(\b|\d)"#, "hunyuan"),
        (#"gemma"#, "gemma"),
        (#"perplexity"#, "perplexity"),
        (#"aliyun|\u963F\u91CC\u4E91|\u767E\u70BC|alibaba"#, "alibabacloud"),
        (#"bytedance|\u706B\u5C71"#, "bytedance"),
        (#"silicon|\u7845\u57FA"#, "siliconflow"),
        (#"ollama"#, "ollama"),
        (#"github"#, "github"),
        (#"cloudflare"#, "cloudflare"),
        (#"minimax"#, "minimax"),
        (#"xai"#, "xai"),
        (#"kimi|k3"#, "kimi"),
        (#"moonshot|\u6708\u4E4B\u6697\u9762"#, "moonshot"),
        (#"step|\u9636\u8DC3"#, "stepfun"),
        (#"intern|\u4E66\u751F"#, "internlm"),
        (#"cohere|command-.+"#, "cohere"),
        (#"cerebras"#, "cerebras"),
        (#"nvidia|nemotron|\u82F1\u4F1F\u8FBE"#, "nvidia"),
        (#"sensenova|sensetime|sensechat|\u5546\u6C64|\u65E5\u65E5\u65B0"#, "sensenova"),
        (#"vercel"#, "vercel"),
        (#"groq"#, "groq"),
        (#"thinking.?machines|inkling"#, "thinkingmachines"),
        (#"mimo|xiaomi|\u5C0F\u7C73"#, "xiaomimimo"),
        (#"longcat"#, "longcat"),
    ]
}

/// An avatar that opens the choices for changing it
struct AvatarEditor: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let name: String
    @Binding var avatar: Avatar
    var size = 40.0
    var showsPencil = false
    @State private var isAsking = false
    @State private var picksPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var asksEmoji = false
    @State private var asksURL = false
    @State private var text = ""

    var body: some View {
        Button { isAsking = true } label: {
            AvatarView(name: name, avatar: avatar, size: size)
                .overlay(alignment: .bottomTrailing) {
                    if showsPencil {
                        Image(systemName: "pencil")
                            .font(.system(size: size * 0.16, weight: .semibold))
                            .frame(width: size * 0.32, height: size * 0.32)
                            .background(.regularMaterial, in: .circle)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change avatar")
        .confirmationDialog("Change Avatar", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Choose Photo") { picksPhoto = true }
            Button("Choose Emoji") { text = ""; asksEmoji = true }
            Button("Enter Web Address") { text = ""; asksURL = true }
            Button("Remove Avatar", role: .destructive) { avatar = .none }
        }
        .photosPicker(isPresented: $picksPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) {
            guard let photo else { return }
            self.photo = nil
            Task {
                guard let data = try? await photo.loadTransferable(type: Data.self), let image = UIImage(data: data),
                      let small = image.preparingThumbnail(of: Self.square(image.size)), let jpeg = small.jpegData(compressionQuality: 0.85),
                      let file = try? engine.store.files.save(jpeg, extension: "jpg") else { return }
                avatar = .image(file)
            }
        }
        .textPrompt("Choose Emoji", isPresented: $asksEmoji, text: $text, placeholder: "🙂") { if let first = $0.trimmed.first { avatar = .emoji(String(first)) } }
        .textPrompt("Address of the Picture", isPresented: $asksURL, text: $text, placeholder: "https://") { if let url = $0.trimmed.nonBlank { avatar = .image(url) } }
    }

    private static func square(_ size: CGSize) -> CGSize {
        let scale = min(1, 600 / max(size.width, size.height, 1))
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}
