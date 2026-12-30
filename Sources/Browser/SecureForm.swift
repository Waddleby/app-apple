import QuickLook
import SwiftUI

extension BrowserForm {
    var verb: String { signIn ? "Sign In…" : fields.isEmpty ? "Check and Confirm…" : "Fill In and Confirm…" }
}

/// The form of a website, shown by us. What the owner types goes to the page and stays nowhere:
/// not in the chat, the outbox, a draft or what the assistant gets. Closing the sheet forgets it.
@Observable final class FormSeat: Identifiable {
    let job, place: String
    let shot: Int?
    let form: BrowserForm
    var values: [String: String] = [:]
    fileprivate(set) var sending = false
    fileprivate(set) var problem: String?
    /// Set once the form is gone from the page, so it can't be sent again.
    fileprivate(set) var outcome: String?

    init(job: String, place: String, shot: Int?, form: BrowserForm) {
        (self.job, self.place, self.shot, self.form) = (job, place, shot, form)
    }
}

struct SecureFormView: View {
    let chat: ServerChat
    let seat: FormSeat
    @Environment(Model.self) private var model
    #if os(iOS)
    @Environment(\.scenePhase) private var phase
    #endif
    @State private var picture = false
    @FocusState private var focus: String?

    private var name: String { chat.workspace?.identity?.name ?? "Pip" }
    private var form: BrowserForm { seat.form }
    private var verb: String { form.signIn ? "Sign In" : "Confirm" }
    private var missing: Bool { form.fields.contains { $0.required && (seat.values[$0.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } }

    var body: some View {
        #if os(iOS)
        NavigationStack {
            fields
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(heading).navigationSubtitle(form.site).inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { cancel }
                    ToolbarItem(placement: .confirmationAction) {
                        if seat.sending { ProgressView().controlSize(.small) } else { Button(verb, role: .confirm, action: send).disabled(missing) }
                    }
                    // Number pads have no Return key.
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(focus.flatMap(after) == nil ? "Done" : "Next", action: next)
                    }
                }
        }
        .withinDisplayRegion()
        // The app switcher keeps a picture of what is open.
        .overlay { if phase != .active { Rectangle().fill(.background).ignoresSafeArea() } }
        #else
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
                Text(verbatim: form.site).font(.subheadline).foregroundStyle(.readable)
            }
            .padding(.horizontal, 20).padding(.top, 18)
            fields
        }
        .safeAreaBar(edge: .bottom) {
            HStack(spacing: 10) {
                Spacer()
                cancel.keyboardShortcut(.cancelAction)
                // Return goes to the next field, so it doesn't press this.
                Button(action: send) { if seat.sending { ProgressView().controlSize(.small) } else { Text(verb) } }
                    .buttonStyle(.borderedProminent).disabled(missing || seat.sending)
            }
            .controlSize(.large).padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(width: 480).frame(minHeight: 420, idealHeight: 620)
        #endif
    }

    private var fields: some View {
        ScrollViewReader { place in
        Form {
            if let problem = seat.problem {
                Section { Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(WordColor(.red)) }.id("problem")
            }
            Section {
                if !form.secure {
                    Label("This page isn’t encrypted. Others could read what you send.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(WordColor(.orange))
                }
                ForEach(form.summary ?? [], id: \.self) { Text(verbatim: $0) }
                ForEach(form.details.enumerated(), id: \.offset) { _, detail in
                    LabeledContent(detail.label.nonEmpty ?? "Entry") { Text(verbatim: detail.value.readableDay).foregroundStyle(.readable) }
                }
                Text(verbatim: "\(verb) presses “\(form.button)” once.")
                if let shot = seat.shot {
                    DisclosureGroup("Show the page", isExpanded: $picture) {
                        EnlargingPicture(chat: chat, job: seat.job, step: shot)
                    }
                }
            } header: {
                let promise = form.fields.isEmpty ? "Nothing is sent before you confirm." : "\(name) can’t see this, and it isn’t saved here."
                // A lock would promise more than a page without encryption can keep.
                Label { Text(verbatim: promise) } icon: { if form.secure { Image(systemName: "lock.fill") } }
                    .font(.subheadline).foregroundStyle(.readable).textCase(nil).padding(.bottom, 6)
            }
            if !form.fields.isEmpty {
                Section { ForEach(form.fields) { field($0) } }
            }
            Section { Button("Decline", role: .destructive, action: decline).frame(maxWidth: .infinity) } footer: { Text(verbatim: "Nothing is sent, and \(name) goes on without it.") }
        }
        // Shows the field after this one as well. It has to be on the display before Return can go to it.
        .task(id: focus) {
            guard let focus, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            withAnimation { place.scrollTo(after(focus) ?? focus) }
        }
        .onChange(of: seat.problem) {
            guard let problem = seat.problem else { return }
            withAnimation { place.scrollTo("problem", anchor: .top) }
            AccessibilityNotification.Announcement(problem).post()
        }
        }
        // The page can change while this is open. An old form is never sent.
        .onChange(of: chat.browserJob(seat.job).map { $0.form?.id }) { _, now in
            guard let now, now != form.id, !seat.sending, seat.outcome == nil else { return }
            seat.values = [:]
            seat.outcome = now == nil ? "This was settled or has expired. Check the card." : "The page changed, so nothing was sent. Review it again."
        }
        .formStyle(.grouped)
        .disabled(seat.sending)
        .privacySensitive()
        .alert(seat.outcome ?? "", isPresented: .init { seat.outcome != nil } set: { if !$0 { model.secureForm = nil } }) { Button("OK") {} }
        .interactiveDismissDisabled(seat.sending || !seat.values.isEmpty)
    }

    private var heading: String { form.signIn ? "Sign In" : form.fields.isEmpty ? "Confirm" : "Your Details" }
    private var cancel: some View { Button("Cancel", role: .cancel) { model.secureForm = nil }.disabled(seat.sending) }

    @ViewBuilder private func field(_ field: BrowserForm.Field) -> some View {
        let label = (field.label.nonEmpty ?? "Entry") + (field.required ? "" : " (optional)")
        let text = Binding { seat.values[field.id] ?? "" } set: { seat.values[field.id] = $0.isEmpty ? nil : String($0.prefix(4000)) }
        switch field.kind {
        case "check":
            Toggle((field.label.nonEmpty ?? "Agree") + (field.required ? "" : " (optional)"), isOn: Binding { seat.values[field.id] == "yes" } set: { seat.values[field.id] = $0 ? "yes" : nil })
        case "choice":
            Picker(label, selection: text) {
                if !field.required || seat.values[field.id] == nil { Text("–").tag("") }
                ForEach(field.options ?? [], id: \.self) { Text(verbatim: $0).tag($0) }
            }
        case "password": LabeledField(label, id: field.id, focus: $focus) { SecureField(label, text: text, prompt: Text(verbatim: " ")).textContentType(.password).submitLabel(after(field.id) == nil ? .done : .next).onSubmit { focus = after(field.id) } }
        case "area": LabeledField(label, id: field.id, focus: $focus) { TextField(label, text: text, prompt: Text(verbatim: " "), axis: .vertical).lineLimit(1...6) }
        default:
            LabeledField(label, id: field.id, focus: $focus) {
                TextField(label, text: text, prompt: Text(verbatim: " ")).submitLabel(after(field.id) == nil ? .done : .next).onSubmit { focus = after(field.id) }.autocorrectionDisabled().textContentType(content(field))
                    #if os(iOS)
                    .keyboardType(keyboard(field)).textInputAutocapitalization(field.kind == "text" && field.autocomplete != "username" ? .words : .never)
                    #endif
            }
        }
    }

    #if os(iOS)
    private func keyboard(_ field: BrowserForm.Field) -> UIKeyboardType {
        switch field.kind {
        case "email": .emailAddress
        case "tel": .phonePad
        case "number", "code": .numberPad
        case "date": .numbersAndPunctuation
        default: .default
        }
    }
    private func content(_ field: BrowserForm.Field) -> UITextContentType? { Self.contents[field.kind == "code" ? "code" : field.autocomplete ?? field.kind] }
    private static let contents: [String: UITextContentType] = ["name": .name, "given-name": .givenName, "family-name": .familyName, "email": .emailAddress, "tel": .telephoneNumber, "organization": .organizationName, "street-address": .fullStreetAddress, "address-line1": .streetAddressLine1, "address-line2": .streetAddressLine2, "postal-code": .postalCode, "address-level2": .addressCity, "username": .username, "code": .oneTimeCode]
    #else
    private func content(_ field: BrowserForm.Field) -> NSTextContentType? { field.kind == "code" ? .oneTimeCode : field.autocomplete == "username" ? .username : nil }
    #endif

    /// Return goes through the fields and never sends.
    private func next() { focus = focus.flatMap(after) }
    private func after(_ id: String) -> String? {
        let ids = typed
        return ids.firstIndex(of: id).flatMap { ids.indices.contains($0 + 1) ? ids[$0 + 1] : nil }
    }
    private var typed: [String] { form.fields.filter { !["check", "choice"].contains($0.kind) }.map(\.id) }
    private func decline() {
        let seat = seat
        seat.sending = true
        seat.problem = nil
        Task {
            defer { seat.sending = false }
            do {
                try await chat.api.declineForm(seat.job, form: seat.form.id)
                seat.values = [:]
                if model.secureForm === seat { model.secureForm = nil }
            } catch { seat.problem = "Not declined. " + (error as? ChatError ?? .unavailable).localizedDescription }
            await chat.refresh()
        }
    }
    private func send() {
        let seat = seat, form = seat.form
        seat.sending = true
        seat.problem = nil
        Task {
            defer { seat.sending = false }
            do {
                let result = try await chat.api.sendForm(seat.job, form: form.id, values: seat.values.filter { !$0.value.isEmpty })
                switch result.state {
                case "problem": seat.problem = result.message ?? "The page doesn’t accept this. Check what you entered."
                case "sent": if model.secureForm === seat { model.secureForm = nil }
                case "unsure": seat.outcome = "It’s unclear whether this was sent. \(name) looks at the page."
                default: seat.outcome = "The page changed, so nothing was sent. \(name) checks it again."
                }
            } catch {
                // Never offer to send it again when the answer is lost.
                seat.outcome = "No answer about this form. The job shows what happened."
            }
            if seat.problem == nil { seat.values = [:] }
            await chat.refresh()
        }
    }
}

/// A field with its name above it, because a placeholder disappears while typing. All of the row starts typing.
private struct LabeledField<Content: View>: View {
    let label, id: String
    let focus: FocusState<String?>.Binding
    let content: Content
    init(_ label: String, id: String, focus: FocusState<String?>.Binding, @ViewBuilder content: () -> Content) {
        (self.label, self.id, self.focus) = (label, id, focus)
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: label).font(.footnote).foregroundStyle(.readable).accessibilityHidden(true)
            content.labelsHidden().focused(focus, equals: id).accessibilityLabel(label)
                #if os(macOS)
                .textFieldStyle(.roundedBorder)
                #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        .onTapGesture { focus.wrappedValue = id }
    }
}

extension String {
    /// Websites keep days as 2031-05-09. Nobody reads them that way.
    var readableDay: String {
        guard wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil, let day = try? Date(self, strategy: .iso8601.year().month().day()) else { return self }
        var style = Date.FormatStyle(date: .complete, time: .omitted)
        style.timeZone = .gmt
        return day.formatted(style)
    }
}

/// A picture that opens full screen.
struct EnlargingPicture: View {
    let chat: ServerChat
    let job: String
    let step: Int
    var box: BrowserRun.Box?
    @State private var preview: URL?

    var body: some View {
        Button {
            guard let data = PagePictures.shared.page(chat, job, step)?.data else { return }
            let file = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("jpg")
            if (try? data.write(to: file, options: .atomic)) != nil { preview = file }
        } label: {
            JobPicture(chat: chat, job: job, step: step, box: box).clipShape(.rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.12)) }.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Picture of the page").accessibilityHint("Enlarges the picture")
        .quickLookPreview($preview)
        .onChange(of: preview) { old, _ in if let old { try? FileManager.default.removeItem(at: old) } }
    }
}
