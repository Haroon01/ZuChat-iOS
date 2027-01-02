import PhotosUI
import SwiftUI
import ZuChatCore

/// One assistant, with everything but what few people change
struct AssistantPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let id: ID
    @State private var picksTags = false
    /// A shorter time that deletes chats at once
    @State private var life: ChatLife?
    @State private var asksLife = false

    var body: some View {
        let assistant = engine.binding(assistant: id), value = assistant.wrappedValue
        Page(value.title, isInline: true) {
            AvatarEditor(name: value.title, avatar: assistant.avatar, size: 96, showsPencil: true)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            Section {
                LabeledContent("Name") { TextField("Default Assistant", text: assistant.name).multilineTextAlignment(.trailing).accessibilityLabel("Name") }
            }
            Section {
                PageLink("Instructions", value: value.summary.map { String($0.prefix(80)).replacing(/\s+/, with: " ") } ?? "None", .instructions(id))
                ModelField(title: "Model", id: assistant.modelID, thinking: assistant.reasoning, fallback: engine.settings.chatModelID, other: "Default Model")
                PageLink("Memory", value: value.memory ? "On" : "Off", .memory(id))
                PageLink("Tools", value: value.localTools.isEmpty ? "None" : value.localTools.count.formatted(), .tools(id))
            }
            Section {
                SwitchRow("Context Window", isOn: Binding { value.contextWindow != nil } set: { on in
                    withAnimation { assistant.wrappedValue.contextWindow = on ? engine.settings.contextWindow : nil }
                })
                if let tokens = value.contextWindow {
                    ContextSlider(title: "Tokens", tokens: Binding { tokens } set: { assistant.wrappedValue.contextWindow = $0 }, model: engine.model(value.modelID) ?? engine.model(engine.settings.chatModelID))
                }
            } footer: { Text(value.contextWindow == nil ? "Uses the one set under Chats." : ContextSlider.explanation) }
            Section { CachingPicker(caching: assistant.caching, fallback: engine.settings.caching) } footer: {
                Text("Default follows Settings, now \(engine.settings.caching == .off ? "off" : engine.settings.caching.title). Turn off for one-off questions. 1 hour suits slow chats, but costs more to start.")
            }
            Section {
                Button { picksTags = true } label: {
                    LabeledContent("Tags") {
                        let names = engine.settings.tags.filter { value.tags.contains($0.id) }.map(\.name)
                        Text(names.isEmpty ? "None" : names.joined(separator: ", ")).lineLimit(2)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Section {
                BackgroundPicker(background: assistant.background)
                if value.background != nil { SliderRow(title: "Opacity", value: assistant.backgroundOpacity, range: 0...1, step: 0.05) }
            }
            Section {
                SwitchRow("Private", isOn: Binding { value.isPrivate } set: { setPrivate($0) })
                if value.isPrivate {
                    Picker("Delete Chats", selection: Binding { value.chatLife } set: { setLife($0) }) {
                        Text("Never").tag(ChatLife?.none)
                        Text("After 1 Hour").tag(ChatLife?.some(.hour))
                        Text("After 1 Day").tag(ChatLife?.some(.day))
                        Text("After 7 Days").tag(ChatLife?.some(.week))
                    }
                }
            } footer: {
                Text("A private assistant opens with Face ID or the passcode, and asks again when the app was left for five minutes. Its chats are left out of searches of all assistants, its memories are its own, and text copied from it stays on this iPhone."
                    + (value.isPrivate ? " Its chats can be deleted some time after their last message, which happens while the app is open. Backups hold them like any others." : ""))
            }
            Section { PageLink("Advanced", .advanced(id)) }
        }
        .sheet(isPresented: $picksTags) { TagSheet(tags: assistant.tags) }
        .confirmation("Delete Older Chats?", isPresented: $asksLife, message: "Chats of this assistant whose last message is older than that are deleted now. This cannot be undone.") {
            assistant.wrappedValue.chatLife = life
            app.deleteOldChats(withOpen: false)
        }
    }

    private func setLife(_ new: ChatLife?) {
        life = new
        let isOld = { (chat: ChatSummary) in new.map { -chat.updatedAt.timeIntervalSinceNow >= $0.seconds } ?? false }
        if (try? engine.store.chats(of: id).contains(where: isOld)) == true { asksLife = true } else { engine.binding(assistant: id).wrappedValue.chatLife = new }
    }

    private func setPrivate(_ on: Bool) {
        guard !on || Lock.isPossible else {
            return app.say("Set a passcode for this iPhone first, in its settings. A private assistant opens with it or with Face ID.")
        }
        let title = engine.settings.assistant(id).title
        Task {
            guard await app.lock.ask(on ? "Make “\(title)” private" : "Make “\(title)” an ordinary assistant") else { return }
            var assistant = engine.settings.assistant(id)
            let hadShared = on && assistant.memory && assistant.sharedMemory
            assistant.isPrivate = on
            if on { assistant.sharedMemory = false }
            app.lock.unlock(id)
            withAnimation { engine.settings.update(assistant) }
            if hadShared {
                app.say("Its memory starts empty. What it remembered so far is still in the memory that other assistants share. If something private is in there, delete it by hand.")
            }
        }
    }
}

private struct TagSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Engine.self) private var engine
    @Binding var tags: [ID]
    @State private var name = ""

    var body: some View {
        @Bindable var engine = engine
        NavigationStack {
            List {
                HStack {
                    TextField("New tag", text: $name).onSubmit(add)
                    Button("Add", systemImage: "plus.circle.fill", action: add).iconInRow().disabled(name.isBlank)
                }
                ForEach($engine.settings.tags) { $tag in
                    HStack {
                        TextField("Tag", text: $tag.name)
                        Toggle(tag.name, isOn: Binding { tags.contains(tag.id) } set: { on in
                            tags.removeAll { $0 == tag.id }
                            if on { tags.append(tag.id) }
                        })
                        .labelsHidden()
                    }
                }
                .onDelete { offsets in
                    let removed = Set(offsets.map { engine.settings.tags[$0].id })
                    engine.settings.tags.remove(atOffsets: offsets)
                    engine.settings.assistants = engine.settings.assistants.map { assistant in
                        var assistant = assistant
                        if !removed.isDisjoint(with: assistant.tags) { assistant.tags.removeAll(where: removed.contains) }
                        return assistant
                    }
                }
            }
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }
        .scrollContentBackground(.hidden)
        .presentationDetents([.medium, .large])
    }

    private func add() {
        guard let name = name.trimmed.nonBlank else { return }
        let tag = Tag(name: name)
        engine.settings.tags.append(tag)
        tags.append(tag.id)
        self.name = ""
    }
}

private struct BackgroundPicker: View {
    @Environment(Engine.self) private var engine
    @Binding var background: String?
    @State private var picks = false
    @State private var photo: PhotosPickerItem?
    @State private var asksURL = false
    @State private var url = ""

    var body: some View {
        HStack {
            Text("Background")
            Spacer()
            Menu {
                Button("Choose Photo", systemImage: "photo") { picks = true }
                Button("Enter Web Address", systemImage: "link") { url = ""; asksURL = true }
                if background != nil { Button("Remove Background", systemImage: "trash", role: .destructive) { replace(nil) } }
            } label: {
                if let background {
                    RemotePicture(url: background, side: 56) { Color.gray.opacity(0.3) }.frame(width: 44, height: 56).clipShape(.rect(cornerRadius: 12))
                } else { Image(systemName: "photo.badge.plus").font(.title3) }
            }
            .accessibilityLabel(background == nil ? "Select Background Image" : "Change Background Image")
        }
        .photosPicker(isPresented: $picks, selection: $photo, matching: .images)
        .onChange(of: photo) {
            guard let item = photo else { return }
            photo = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let file = try? engine.store.files.save(data, extension: item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg") else { return }
                replace(file)
            }
        }
        .textPrompt("Address of the Picture", isPresented: $asksURL, text: $url, placeholder: "https://") { if let url = $0.trimmed.nonBlank { replace(url) } }
    }

    private func replace(_ new: String?) {
        if let background, engine.settings.assistants.count(where: { $0.background == background }) == 1 { engine.store.files.delete(background) }
        background = new
    }
}

struct AssistantToolsPage: View {
    @Environment(Engine.self) private var engine
    let id: ID

    private static let tools: [(LocalTool, String, String, String)] = [
        (.javascript, "JavaScript", "Runs small scripts, such as for sums", "curlybraces"),
        (.time, "Date and Time", "Looks up the date, the time and the time zone", "clock"),
        (.clipboard, "Clipboard", "Reads and writes the text you copied", "clipboard"),
        (.askUser, "Ask Me Questions", "Asks you when something is not clear", "questionmark.bubble"),
        (.calendar, "Calendar", "Reads your events and adds new ones", "calendar"),
        (.chart, "Charts", "Draws lines, bars and points", "chart.xyaxis.line"),
    ]

    var body: some View {
        let assistant = engine.binding(assistant: id)
        Page("Tools") {
            Section {
                ForEach(Self.tools, id: \.0) { tool, title, detail, symbol in
                    SwitchRow(title, detail, symbol: symbol, isOn: Binding { assistant.wrappedValue.localTools.contains(tool) } set: { on in
                        assistant.wrappedValue.localTools.removeAll { $0 == tool }
                        if on { assistant.wrappedValue.localTools.append(tool) }
                        if on, tool == .calendar { Task { _ = await Calendars.allowed() } }
                    })
                }
            } footer: { Text("What the assistant may use while it replies. The model has to support tools.") }
        }
    }
}
