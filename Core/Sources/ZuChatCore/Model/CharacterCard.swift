import Foundation

extension Assistant {
    /// Reads a Tavern character card: its JSON, or a picture with the JSON inside
    public init(characterCard data: Data) throws {
        let json = try Self.isPNG(data) ? Self.card(inPNG: data) : JSON(parsing: data)
        guard let spec = json["spec"].string else { throw APIError("This is not a character card") }
        guard ["chara_card_v2", "chara_card_v3"].contains(spec) else { throw APIError("Unsupported card type: \(spec)") }
        let card = json["data"]
        guard let name = card["name"].string?.nonBlank else { throw APIError("The character card has no name") }
        self.init(name: name)
        func section(_ title: String, _ key: String) -> String { "## \(title)\n\(card[key].string?.nonBlank ?? "Empty")" }
        systemPrompt = ([
            "You are roleplaying as \(name).", card["system_prompt"].string?.nonBlank,
            section("Description of the character", "description"), section("Personality of the character", "personality"), section("Scenario", "scenario"),
        ] as [String?]).compactMap(\.self).joined(separator: "\n\n")
        if let greeting = card["first_mes"].string?.nonBlank { presets = [.assistant(greeting)] }
    }

    public static func isPNG(_ data: Data) -> Bool { data.starts(with: [0x89, 0x50, 0x4E, 0x47]) }

    /// The card is Base64 text in a chunk of the picture named "ccv3" or "chara"
    private static func card(inPNG data: Data) throws -> JSON {
        let bytes = [UInt8](data)
        var found: [String: String] = [:], at = 8
        while at + 12 <= bytes.count {
            let length = bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            guard at + 12 + length <= bytes.count else { break }
            let content = bytes[(at + 8)..<(at + 8 + length)]
            if bytes[at + 4..<at + 8].elementsEqual("tEXt".utf8), let end = content.firstIndex(of: 0) {
                found[String(decoding: content[..<end], as: UTF8.self).lowercased()] = String(decoding: content[(end + 1)...], as: UTF8.self)
            }
            at += 12 + length
        }
        guard let text = found["ccv3"] ?? found["chara"], let json = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else {
            throw APIError("This picture holds no character card")
        }
        return try JSON(parsing: json)
    }

    /// A message as the template turns it into what the model reads
    public func rendered(_ text: String, role: Role, at date: Date = .now) -> String {
        let sent = DateText.local(date)
        return Template.render(template, [
            "message": text, "role": role.rawValue, "date": String(sent.prefix(10)), "time": String(sent.dropFirst(11).prefix(8)),
        ])
    }
}
