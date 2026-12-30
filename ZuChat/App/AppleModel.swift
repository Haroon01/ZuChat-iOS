import FoundationModels
import UIKit
import ZuChatCore

/// Apple's own model on the iPhone, which can write the titles of chats. It is free and works without a connection.
enum AppleModel {
    // Naming what a chat is about must not fail because of what it is about
    private static let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)

    /// Why it cannot be used; nil when it can
    static var problem: String? {
        if case .unavailable(let reason) = model.availability {
            switch reason {
            case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in Settings"
            case .modelNotReady: return "Still downloading"
            default: return "Device Unsupported"
            }
        }
        return model.supportsLocale() ? nil : "Not available in your language"
    }

    /// A small model follows a short prompt best
    private static let instructions = "You write titles for chats. A title has 2 to 5 words, says what the chat is about and is in the language of the chat. Answer with the title only."

    static func title(_ chat: String) async throws -> String {
        while true {
            if let problem { throw APIError(problem) }
            let began = UIApplication.shared.applicationState
            do {
                let session = LanguageModelSession(model: model, instructions: instructions)
                return try await session.respond(to: "The chat:\n\n\(chat)\n\nThe title of this chat:", options: GenerationOptions(maximumResponseTokens: 60)).content
            } catch {
                try Task.checkCancellation()
                // iOS slows it down or stops it while the app is in the background. It is tried again when the app is back.
                if began == .active, UIApplication.shared.applicationState == .active { throw error }
                while UIApplication.shared.applicationState != .active { try await Task.sleep(for: .seconds(1)) }
            }
        }
    }
}
