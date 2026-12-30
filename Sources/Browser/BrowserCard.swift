import SwiftUI

extension BrowserWork {
    var look: (name: String, symbol: String, color: Color) {
        switch yours == true ? "yours" : state {
        case "yours": ("You’re in control", "hand.point.up.left.fill", .accentColor)
        case "working": ("Working", "ellipsis", .accentColor)
        case "waiting": ("Needs you", "hand.raised.fill", .yellow)
        case "done": ("Done", "checkmark", .green)
        case "stopped": ("Stopped", "stop.fill", .secondary)
        case "failed": ("Didn’t work", "xmark", .red)
        default: ("Update", "globe", .secondary)
        }
    }
    /// The last step of a finished job only repeats its state.
    var detail: String? { if yours == true || form != nil { return nil }; let text = question?.text ?? step; return text == look.name ? nil : text }
}

private extension Color {
    static let needsYou = Color(red: 1, green: 0.823, blue: 0.247)
}

/// What a job is doing, as a shape and words first and a color second.
struct JobState: View {
    let work: BrowserWork
    var body: some View {
        let waiting = work.state == "waiting" && work.yours != true
        Label(work.look.name, systemImage: work.look.symbol).font(.footnote.weight(.semibold))
            .foregroundStyle(waiting ? AnyShapeStyle(.black) : AnyShapeStyle(WordColor(work.look.color)))
            .padding(.horizontal, waiting ? 9 : 0).padding(.vertical, waiting ? 3 : 0)
            .background(waiting ? AnyShapeStyle(.yellow) : AnyShapeStyle(.clear), in: .capsule)
    }
}

/// The jobs that stand under one message.
struct BrowserJobs: View {
    let chat: ServerChat
    let jobs: [BrowserWork]
    /// The message they belong to.
    var source: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(jobs) { shown in
                // A follow-up moves the card to its newest message.
                if source == nil || chat.jobMessage(shown.id) == nil || chat.jobMessage(shown.id) == source {
                    let work = shown.current(in: chat.workspace), title = shown.title ?? "Browser"
                    // The result of a finished job is a message of its own and opens the session. One that broke off leaves a small entry.
                    // A task gets the report and answers for itself, so its session stays here.
                    if ["stopped", "failed"].contains(work.state) || work.for == "task" && !work.going { BrowserEntry(chat: chat, work: work, title: title).assistantBubblePosition().padding(.top, 3) } else if work.state != "done" {
                        BrowserCard(chat: chat, title: title, shown: shown)
                    }
                }
            }
        }
        .opensPages()
    }
}

/// One job in the shared browser. It stays the same card from start to end: the page and what happens on it, and below
/// that what the job needs. It grows for a question, a sign-in or an approval and shrinks after the answer.
struct BrowserCard: View {
    @Environment(Model.self) private var model: Model?
    @Environment(\.dynamicTypeSize) private var textSize
    let chat: ServerChat
    let title: String
    let shown: BrowserWork
    @State private var view = UUID()
    @AccessibilityFocusState private var reads: Bool
    private var work: BrowserWork { shown.current(in: chat.workspace) }

    var body: some View {
        let work = work, needs = work.need != nil || work.expired != nil
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(spacing: 0) {
                    // With very large text the words need the room.
                    if !textSize.isAccessibilitySize { JobFace(chat: chat, work: work, short: needs) }
                    strip
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityElement(children: .ignore)
            .accessibilityLabel(title).accessibilityValue(work.spoken).accessibilityHint("Opens the browser").accessibilityAddTraits(.isButton)
            if let decided = work.decided {
                Button(action: open) {
                    Label { Text(verbatim: decided).foregroundStyle(.readable).multilineTextAlignment(.leading) } icon: { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(.green) }
                        .font(.footnote).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).padding(.horizontal, 14).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityHint("Shows all decisions").accessibilityFocused($reads)
                if needs { Divider() }
            }
            if needs { JobNeed(chat: chat, work: work, open: open).padding(14) }
        }
        .frame(maxWidth: 344, alignment: .leading)
        .background(Color.bubble).clipShape(.rect(cornerRadius: 18, style: .continuous))
        .onScrollVisibilityChange(threshold: 0.35) { on in if on { chat.cardsInView.views[work.id, default: []].insert(view) } else { chat.cardsInView.views[work.id]?.remove(view) } }
        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY > 0 } action: { down in if down { chat.cardsInView.below.insert(work.id) } else { chat.cardsInView.below.remove(work.id) } }
        .onDisappear { chat.cardsInView.views[work.id]?.remove(view) }
        // The part with the answers is gone, so VoiceOver goes on at what was decided.
        .onChange(of: work.question?.id) { old, new in if old != nil, new == nil, work.decided != nil { reads = true } }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: title).font(.subheadline.weight(.semibold))
            Text(verbatim: work.line).font(.footnote.weight(work.need == nil ? .regular : .semibold))
                .foregroundStyle(work.need == nil ? Color.white.opacity(0.88) : Color.needsYou)
        }
        .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
        .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 9)
        .background(work.shade)
    }

    private func open() { model?.openBeside(.work(work.id)) }
}

extension BrowserWork {
    /// The second line of the card.
    fileprivate var line: String {
        if let need { return need }
        if let expired { return "Request expired · " + expired.formatted(date: .omitted, time: .shortened) }
        return yours == true ? "You’re using the page" : [now, link?.site].compactMap(\.self).joined(separator: " · ")
    }
    fileprivate var spoken: String { (need == nil ? "" : "Needs you. ") + line }
    /// Why the card doesn't show the page.
    fileprivate var hidden: String? {
        expired != nil ? "The page is closed" : form?.signIn == true ? "Hidden while you sign in" : `private` == true ? "Hidden while your details are on the page" : nil
    }
    fileprivate var shade: Color {
        guard hidden == nil, let tint, tint.count == 7, let value = Int(tint.dropFirst(), radix: 16) else { return Color(red: 0.294, green: 0.337, blue: 0.322) }
        return Color(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

/// The page on the card, or a lock while it can show details of the owner.
private struct JobFace: View {
    let chat: ServerChat
    let work: BrowserWork
    /// Leaves room for what the job needs.
    let short: Bool

    var body: some View {
        Color.clear.aspectRatio(short ? 16 / 6.5 : 16 / 9, contentMode: .fit)
            .overlay(alignment: .top) {
                if let hidden = work.hidden {
                    VStack(spacing: 7) {
                        Image(systemName: "lock").font(.title2)
                        Text(verbatim: hidden).font(.footnote).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.readable).padding(.horizontal, 28).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let shot = work.shot { JobPicture(chat: chat, job: work.id, step: shot, fills: true) }
            }
            .background(.fill.tertiary).clipped()
            .overlay(alignment: .topLeading) { if work.expired == nil { badge.padding(9) } }
    }

    /// It tells the card from a preview of a link.
    private var badge: some View {
        let needs = work.need != nil
        return HStack(spacing: 6) {
            Image(systemName: "macwindow")
            if needs { Text("Needs you") } else if work.yours == true { Text("You’re in control") } else { LiveDot() }
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(needs ? .black : .white)
        .padding(.horizontal, 10).frame(minHeight: 27)
        .background(needs ? Color.needsYou : Color(red: 0.04, green: 0.08, blue: 0.07).opacity(0.86), in: .capsule)
    }
}

/// Says that something happens right now. It stands still with Reduce Motion.
private struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var wide = false
    var body: some View {
        let green = Color(red: 0.373, green: 0.878, blue: 0.651)
        Circle().fill(green).frame(width: 8, height: 8)
            .background { Circle().fill(green.opacity(wide ? 0 : 0.28)).frame(width: 16, height: 16).scaleEffect(wide ? 1.35 : 1) }
            .onAppear { if !still { withAnimation(.easeInOut(duration: 1).repeatForever()) { wide = true } } }
    }
}

/// The part that the card grows by.
private struct JobNeed: View {
    let chat: ServerChat
    let work: BrowserWork
    let open: () -> Void
    @Environment(Model.self) private var model
    @State private var busy = false
    @State private var problem: String?
    /// The question that the owner unfolded.
    @State private var whole: String?
    private var name: String { chat.workspace?.identity?.name ?? "Pip" }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if work.expired != nil {
                Text("You didn’t answer in time, so **nothing was sent**.")
                Text(verbatim: "\(name) opens the page again and asks with what it says then.").font(.footnote).foregroundStyle(.readable)
                wide("Ask Again") { run { try await chat.api.askAgain(work.id) } }
            } else if let question = work.question {
                let folds = question.text.count > 260 && whole != question.id
                JobText(question.text).lineLimit(folds ? 6 : nil)
                if folds { Button("Show All") { whole = question.id }.buttonStyle(.plain).font(.footnote.weight(.semibold)).foregroundStyle(.tint).frame(minHeight: 28).contentShape(.rect) }
                ForEach(question.choices ?? [], id: \.self) { choice in
                    wide(choice, due: false) { run { try await chat.api.tellBrowser(work.id, choice, question: question.id) } }
                }
                JobField(chat: chat, work: work, prompt: question.choices?.isEmpty == false ? "Write your own answer" : "Your answer", inline: true)
            } else if let form = work.form {
                if form.signIn { signIn(form) } else { approval(form) }
                wide(form.signIn ? "Sign In" : "Review") { model.secureForm = FormSeat(job: work.id, place: "card", shot: work.private == true ? nil : work.shot, form: form) }
            } else {
                JobText(work.step)
                wide("Open the Page", open)
            }
            if let problem { Text(verbatim: problem).font(.footnote).foregroundStyle(WordColor(.red)) }
        }
        .font(.subheadline).fixedSize(horizontal: false, vertical: true).disabled(busy)
        .formSheet(chat, job: work.id, place: "card")
    }

    private func wide(_ label: String, due: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: label).foregroundStyle(due ? .white : .primary).frame(maxWidth: .infinity) }
            .buttonStyle(CardButtonStyle(prominent: due)).tint(due ? nil : .secondary)
    }
    private func warning(_ text: String) -> some View {
        Label { Text(verbatim: text).multilineTextAlignment(.leading) } icon: { Image(systemName: "exclamationmark.triangle") }
            .font(.footnote).foregroundStyle(WordColor(.orange))
    }
    @ViewBuilder private func open(_ form: BrowserForm) -> some View {
        if !form.secure { warning("This page isn’t encrypted. Others could read what you send.") }
    }
    @ViewBuilder private func signIn(_ form: BrowserForm) -> some View {
        Text("Sign in to \(Text(verbatim: form.site).fontWeight(.semibold))")
        Text(verbatim: "\(name) can’t see what you enter. The sign-in ends with this job.").font(.footnote).foregroundStyle(.readable)
        open(form)
    }
    /// Every word about the form is from the page or from us. What the model says about it stays out.
    @ViewBuilder private func approval(_ form: BrowserForm) -> some View {
        let summary = form.summary ?? []
        let facts = summary.isEmpty ? form.details.prefix(2).map(\.value.readableDay) : Array(summary.prefix(2))
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: form.opens == true ? "Open \(form.site)" : "“\(form.button)”").fontWeight(.semibold)
            if form.opens != true { Text(verbatim: "on \(form.site)") }
            ForEach(facts, id: \.self) { Text(verbatim: $0) }
        }
        open(form)
        if !form.fields.isEmpty {
            let labels = form.fields.compactMap(\.label.nonEmpty), more = labels.count > 3 ? " and \(labels.count - 3) more" : ""
            warning("Sends your details to \(form.site)" + (labels.isEmpty ? "" : ": " + labels.prefix(3).joined(separator: ", ") + more))
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do { try await action() } catch { problem = "Not sent. " + (error as? ChatError ?? .unavailable).localizedDescription }
            await chat.refresh()
        }
    }
}

/// Leads to a card that needs the owner and is out of sight. The card itself never moves.
struct NeedHint: View {
    let chat: ServerChat
    @Environment(Model.self) private var model

    var body: some View {
        let waiting = chat.browserJobs(in: chat.selectedTopicID).filter { $0.need != nil }
        let cards = chat.cardsInView, next = waiting.first { !cards.shows($0.id) }, name = chat.workspace?.identity?.name ?? "Pip"
        let words = waiting.compactMap { work in work.need.map { "\(name) \($0.lowercasedFirst)" + (work.title.map { ": " + $0 } ?? "") } }.joined(separator: ". ")
        Group {
            if let next, let need = next.need {
                Button { if let anchor = chat.jobAnchor(next.id) { chat.messageTarget = anchor } else { model.openBeside(.work(next.id)) } } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "macwindow")
                        Text(verbatim: "\(name) \(need.lowercasedFirst)")
                        Image(systemName: cards.below.contains(next.id) ? "arrow.down" : "arrow.up")
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.black).multilineTextAlignment(.leading)
                    .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 44)
                    .background(Color.needsYou, in: .capsule).contentShape(.capsule)
                    .shadow(color: .black.opacity(0.25), radius: 9, y: 3)
                }
                .buttonStyle(.plain).padding(.horizontal, 16).padding(.bottom, 8).accessibilityHint("Goes to its card")
            }
        }
        // Read out once. The focus stays where it is.
        .onChange(of: words) { if !words.isEmpty { AccessibilityNotification.Announcement(words).post() } }
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// Pictures of pages that were on screen lately. A timeline can build a row twice when it opens and then shows the one
/// whose loading was cancelled, so the pictures belong to no view.
@Observable final class PagePictures {
    static let shared = PagePictures()
    struct Page { let step: Int; let image: CGImage; let data: Data }
    private var pages: [String: Page] = [:]
    private var missing: Set<String> = []
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var loading: Set<String> = []

    private func key(_ chat: ServerChat, _ job: String, _ step: Int) -> String { "\(chat.account.id)/\(job)/\(step)" }
    func page(_ chat: ServerChat, _ job: String, _ step: Int) -> Page? { pages[key(chat, job, step)] }
    func failed(_ chat: ServerChat, _ job: String, _ step: Int) -> Bool { missing.contains(key(chat, job, step)) }

    func load(_ chat: ServerChat, _ job: String, _ step: Int) {
        let key = key(chat, job, step)
        guard pages[key] == nil, loading.insert(key).inserted else { return }
        Task {
            defer { loading.remove(key) }
            guard let data = try? await chat.api.browserPicture(job, step), let image = AttachmentImport.bitmap(data) else {
                missing.insert(key)
                return
            }
            missing.remove(key)
            pages[key] = Page(step: step, image: image, data: data)
            order.append(key)
            if order.count > 16 { pages[order.removeFirst()] = nil }
        }
    }
}

/// The picture of one step. The last one stays until the next is here.
struct JobPicture: View {
    let chat: ServerChat
    let job: String
    let step: Int
    var box: BrowserRun.Box?
    /// Takes the whole width of a frame and leaves out what doesn't fit below.
    var fills = false
    @State private var last: PagePictures.Page?

    var body: some View {
        let now = PagePictures.shared.page(chat, job, step)
        ZStack {
            if let page = now ?? last {
                Image(decorative: page.image, scale: 1).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
                    .overlay {
                        if let box, page.step == step { StepOutline(box: box, pageWidth: CGFloat(page.image.width)) }
                    }
            } else {
                Rectangle().fill(.quaternary).aspectRatio(16 / 10, contentMode: fills ? .fill : .fit)
                    .overlay { if PagePictures.shared.failed(chat, job, step) { Image(systemName: "photo").font(.title3).foregroundStyle(.secondary) } }
            }
        }
        .onChange(of: [job, String(step)], initial: true) { PagePictures.shared.load(chat, job, step) }
        .onChange(of: now?.step, initial: true) { if let now { last = now } }
    }
}

/// Marks the place on a picture of the page where Pip did something.
struct StepOutline: View {
    let box: BrowserRun.Box
    let pageWidth: CGFloat

    var body: some View {
        GeometryReader { space in
            let scale = space.size.width / pageWidth
            RoundedRectangle(cornerRadius: 6).strokeBorder(.tint, lineWidth: 3)
                .frame(width: box.width * scale + 10, height: box.height * scale + 10)
                .position(x: (box.x + box.width / 2) * scale, y: (box.y + box.height / 2) * scale)
        }
    }
}

/// The buttons that move a job on. The card and its page offer the same.
struct JobAnswers<More: View>: View {
    let chat: ServerChat
    let work: BrowserWork
    /// Which view shows these buttons. Several show the same job, and only one of them may show its form.
    let place: String
    @ViewBuilder let more: More
    @Environment(Model.self) private var model
    @State private var sending = false
    @State private var problem: String?
    @State private var stopping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WrappingRow(spacing: 8) {
                if work.expired != nil {
                    Button("Ask Again") { send { try await chat.api.askAgain(work.id) } }.buttonStyle(CardButtonStyle(prominent: true))
                } else if let form = work.form {
                    Button(form.verb) { model.secureForm = FormSeat(job: work.id, place: place, shot: work.shot, form: form) }.buttonStyle(CardButtonStyle(prominent: true))
                } else if let question = work.question {
                    let choices = question.choices ?? []
                    ForEach(choices, id: \.self) { choice in Button(choice) { answer(choice, question.id) }.buttonStyle(CardButtonStyle(prominent: choices.count < 3)) }
                }
                more
                if chat.workItem(work.id)?.actions?.stop != nil { Button("Stop", role: .destructive) { stopping = true }.buttonStyle(CardButtonStyle()).tint(.secondary).stopsJob(work, chat, $stopping) }
            }
            .buttonStyle(CardButtonStyle()).disabled(sending)
            if let problem { Text(verbatim: problem).font(.footnote).foregroundStyle(WordColor(.red)) }
        }
        .formSheet(chat, job: work.id, place: place)
    }

    private func answer(_ text: String, _ question: String) { send { try await chat.api.tellBrowser(work.id, text, question: question) } }
    private func send(_ action: @escaping () async throws -> Void) {
        sending = true
        problem = nil
        Task {
            defer { sending = false }
            do {
                try await action()
            } catch {
                problem = "Not sent. " + (error as? ChatError ?? .unavailable).localizedDescription
            }
            await chat.refresh()
        }
    }
}

/// Shows the form of a job where it was opened.
private struct FormSheet: ViewModifier {
    let chat: ServerChat
    let job, place: String
    @Environment(Model.self) private var model
    private var seat: FormSeat? { model.secureForm.flatMap { $0.job == job && $0.place == place ? $0 : nil } }

    func body(content: Content) -> some View {
        content.sheet(item: Binding { seat } set: { next in
            // Folding an iPhone Duo takes this view away. What the owner entered stays, and the next view shows it again.
            #if os(iOS)
            if next == nil, model.secureForm?.values.isEmpty == true { model.secureForm = nil }
            #else
            if next == nil { model.secureForm = nil }
            #endif
        }) { SecureFormView(chat: chat, seat: $0) }
    }
}

extension View {
    fileprivate func formSheet(_ chat: ServerChat, job: String, place: String) -> some View { modifier(FormSheet(chat: chat, job: job, place: place)) }
    /// A stopped job loses its page for good, so the app asks first.
    func stopsJob(_ work: BrowserWork, _ chat: ServerChat, _ asking: Binding<Bool>) -> some View {
        confirmationDialog("Stop “\(work.title ?? "this job")”?", isPresented: asking, titleVisibility: .visible) {
            Button("Stop Job", role: .destructive) { if let stop = chat.workItem(work.id)?.actions?.stop { Task { await chat.run(stop) } } }
            Button("Keep Going", role: .cancel) {}
        } message: { Text("Its page closes, and you can’t reopen it.") }
    }
}

/// Buttons in a row, and in more rows when they don't fit.
struct WrappingRow: Layout {
    var spacing: CGFloat = 8

    private func rows(_ width: CGFloat, _ views: Subviews) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = [], used: CGFloat = 0
        for (index, view) in views.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            // Long words at a large text size take more lines instead.
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if rows.isEmpty || used + spacing + size.width > width {
                rows.append([])
                used = -spacing
            }
            rows[rows.count - 1].append((index, size))
            used += spacing + size.width
        }
        return rows
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(proposal.width ?? .infinity, subviews)
        let heights = rows.map { $0.map(\.size.height).max() ?? 0 }
        let widths = rows.map { $0.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(0, $0.count - 1)) }
        return CGSize(width: widths.max() ?? 0, height: heights.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.minX
            let height = row.map(\.size.height).max() ?? 0
            for item in row {
                subviews[item.index].place(at: CGPoint(x: x, y: y + (height - item.size.height) / 2), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += height + spacing
        }
    }
}
