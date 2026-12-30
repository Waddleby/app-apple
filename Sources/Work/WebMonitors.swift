import SwiftUI

struct MonitorDraft: View {
    let chat: ServerChat
    let topicID: String?
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""
    @State private var destination: String
    @State private var occupied = false
    @FocusState private var typing: Bool
    #if os(macOS)
    @State private var fieldsHeight: CGFloat = 200
    #endif

    init(chat: ServerChat, topicID: String?) {
        self.chat = chat
        self.topicID = topicID
        _destination = State(initialValue: topicID ?? chat.account.chatId)
    }

    private var prompt: String { request.trimmed }
    private var message: String { "Set up a web monitor. " + prompt }
    private var topics: [WorkTopic] { chat.workspace?.topics.filter { !$0.archived } ?? [] }
    private var unavailable: Bool {
        destination != chat.account.chatId && !topics.contains(where: { $0.id == destination })
    }

    private var issue: String? {
        if chat.readProblem != nil { return chat.waiting("Reconnect to review a new monitor.") }
        if chat.workspace?.paused == true { return "Resume background work to start monitoring." }
        if chat.workspace?.initiative == "Quiet" { return "Choose Balanced or Proactive in Your Day to start monitoring." }
        if unavailable {
            return topicID == nil ? "This topic is no longer available. Choose another chat." : "This topic is no longer available."
        }
        if message.utf8.count > ChatCommand.limit { return "Shorten this request to fit in one message." }
        if occupied { return "Finish your current message first." }
        return nil
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 18) {
            Label("New Web Monitor", systemImage: "binoculars").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { fields }
                    .padding(2)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { fieldsHeight = ceil($0) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minHeight: 140, idealHeight: min(fieldsHeight, 420), maxHeight: 420)
            HStack(spacing: 10) {
                Spacer()
                cancel.labelStyle(.titleOnly).keyboardShortcut(.cancelAction)
                review.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(minWidth: 320, idealWidth: 474, maxWidth: 474)
        .presentationSizing(.fitted)
        .onAppear { typing = true }
        #else
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { fields }
                    .padding(20).frame(maxWidth: 620, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Web Monitor").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { cancel.labelStyle(.iconOnly) }
                ToolbarItem(placement: .confirmationAction) { review }
            }
        }
        .withinDisplayRegion()
        .onAppear { typing = true }
        #endif
    }

    @ViewBuilder private var destinationField: some View {
        let title = chat.topicTitle(destination)
        if topicID == nil && (!topics.isEmpty || unavailable) {
            Menu {
                Picker("Review in", selection: $destination) {
                    if unavailable { Text("Unavailable topic").tag(destination).disabled(true) }
                    Text("Main Chat").tag(chat.account.chatId)
                    ForEach(topics) { topic in Text(verbatim: topic.title).tag(topic.id) }
                }
                .labelsHidden().pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    ProjectField("Review in", title)
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.medium))
                }
                .lineLimit(nil)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
                .contentShape(.rect)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .accessibilityLabel("Review in")
            .accessibilityValue(Text(verbatim: title))
        } else {
            ProjectField("Review in", title)
        }
    }

    @ViewBuilder private var fields: some View {
        destinationField.onChange(of: destination) { occupied = false }
        VStack(alignment: .leading, spacing: 8) {
            Text("What should \(model.name) watch?").font(.headline).accessibilityHidden(true)
            TextField("What should \(model.name) watch?", text: $request,
                      prompt: Text("Alert me if a nonstop flight from Zurich to Tokyo on April 12 drops below CHF 900."),
                      axis: .vertical)
                .labelsHidden()
                .accessibilityLabel("What should \(model.name) watch?")
                .lineLimit(4...7)
                .textFieldStyle(.plain)
                .focused($typing)
                .padding(12)
                .background(.background, in: .rect(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(typing ? Color.accentColor : .secondary.opacity(0.45), lineWidth: typing ? 2 : 1)
                        .allowsHitTesting(false)
                }
        }
        if let issue {
            Label(issue, systemImage: "exclamationmark.circle")
                .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        Text("Send the draft in chat to start. Pip only searches the web.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var cancel: some View {
        Button(role: .cancel) { dismiss() } label: { Label("Cancel", systemImage: "xmark") }
    }

    private var review: some View {
        Button("Review in Chat") {
            guard chat.prepareDraft(message, for: destination) else {
                occupied = true
                return
            }
            dismiss()
            model.open(conversation: destination)
            model.composerRequest += 1
        }
        .disabled(prompt.isEmpty || issue != nil)
    }
}

struct MonitorButton: View {
    let chat: ServerChat
    let item: WebMonitor
    var inChat = false
    @Environment(Model.self) private var model
    @State private var showing = false

    var body: some View {
        let status = item.status == "active" && chat.reviewsPaused ? "On hold" : item.label
        let reading = item.numeric && !item.unverified && item.value?.isEmpty == false ? item.formatted(item.value) : nil
        let verification = item.unverified ? "\nLatest check unverified" : ""
        Button { if inChat { model.openBeside(.monitor(item.id)) } else { showing = true } } label: {
            ProjectRow(title: item.title, note: status + " · " + item.condition + verification,
                       icon: item.status == "met" ? "checkmark.circle.fill" : "binoculars",
                       value: reading)
                .lineLimit(nil)
        }
        .buttonStyle(.plain)
        .help("View \(item.title)")
        .sheet(isPresented: $showing) { MonitorDetail(chat: chat, id: item.id) }
    }
}
