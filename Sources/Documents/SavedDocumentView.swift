import SwiftUI
import UniformTypeIdentifiers

struct DocumentButton: View {
    let chat: ServerChat
    let item: SavedDocument
    var inOverview = false
    var inChat = false
    @Environment(Model.self) private var model
    @Environment(\.inPane) private var inPane
    @State private var showing = false

    var body: some View {
        let edition = chat.workspace?.documents?.first { $0.id == item.id } ?? item
        let row = ProjectRow(title: edition.title, note: subtitle(edition), icon: "doc.text",
                             warning: edition.outdated == true && edition.updating != true)
            .padding(inChat ? 12 : 0)
            .background(.quaternary.opacity(inChat ? 0.5 : 0), in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        Group {
            if inPane && !inChat {
                NavigationLink(value: DocumentRoute(id: item.id, topic: item.topicId)) { row }
            } else {
                Button { if inChat { model.openBeside(.document(item)) } else { showing = true } } label: { row }
            }
        }
        .buttonStyle(.plain)
        .modifier(BesideOutline(id: item.id, enabled: inChat))
        .help("Read \(edition.title)")
        .sheet(isPresented: $showing) { DocumentReader(chat: chat, item: item) }
    }

    private func subtitle(_ version: SavedDocument) -> String {
        var parts: [String] = []
        if !inOverview { parts.append(chat.topicTitle(item.topicId)) }
        if let number = version.rev { parts.append("Version \(number)") }
        if version.updating == true { parts.append("Updating") }
        else if version.outdated == true { parts.append("Needs review") }
        else if inOverview, let date = version.saved {
            parts.append(date.formatted(.dateTime.month().day()))
        }
        return parts.joined(separator: " · ")
    }
}

struct DocumentWindowID: Hashable, Codable {
    let account: UUID
    let id, topic: String
    var item: SavedDocument { SavedDocument(id: id, topicId: topic, title: "Document", body: nil) }
}

struct DocumentReader: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    private struct Selection: Identifiable {
        let id: Int
        let doc: SavedDocument
        let table: SavedDocument.Sheet
    }
    @State private var grid: Selection?
    @State private var editing: SavedDocument?
    @State private var preview: URL?
    let chat: ServerChat
    let item: SavedDocument
    var standalone = false
    var place = DetailPlace.sheet
    @Environment(Model.self) private var model
    @State private var document: SavedDocument?
    @State private var revision: Int?
    @State private var restore: Restore?
    @State private var restoring = false
    @State private var restoreFailed = false
    @State private var comparison = false
    @State private var problem = false
    @State private var failed = false
    @State private var attempt = 0
    @State private var export: ExportedFile?
    @State private var exportingPDF = false
    @State private var exportFailed = false
    @Environment(\.dynamicTypeSize) private var textSize

    private struct Restore {
        let head, selected: Int
    }

    private var latest: SavedDocument { chat.workspace?.documents?.first { $0.id == item.id } ?? item }
    private var current: Int { max(latest.rev ?? 1, document?.current ?? 1) }
    private var locked: Bool { restoring || chat.locked }
    private var loadKey: [Int] {
        if let revision { return [revision, attempt] }
        return [0, attempt, latest.rev ?? 0, latest.updating == true ? 1 : 0,
                latest.outdated == true ? 1 : 0, latest.following == true ? 1 : 0]
    }

    var body: some View {
        ProjectSheet(title: "Document", width: 880, preferredHeight: 660, resizable: true, place: place) { scroll in
            if let document, let edition = document.rev, let body = document.body {
                page(document, edition: edition, body: body, scroll: scroll)
            } else if failed {
                ContentUnavailableView {
                    Label("Document unavailable", systemImage: "doc")
                } actions: {
                    Button("Try Again") { attempt += 1 }
                }
            } else {
                ProgressView("Opening document…")
                    .frame(maxWidth: .infinity, minHeight: 192)
            }
        } actions: {
            if let document, revision == nil {
                Button("Edit", systemImage: "pencil") { editing = document }.disabled(locked)
            }
            #if os(macOS)
            if !standalone {
                Button("Open in Window", systemImage: "macwindow.badge.plus") {
                    openWindow(value: DocumentWindowID(account: chat.account.id, id: item.id, topic: item.topicId))
                    if place == .sheet { dismiss() } else if model.pane == .item(item.id) { model.closeBeside() }
                }
            }
            #endif
            exportMenu
        }
        .sheet(item: $grid) { selected in
            ArtifactSheet(chat: chat, document: selected.doc, table: selected.table, saved: { attempt += 1 })
        }
        .sheet(item: $editing, onDismiss: { attempt += 1 }) { doc in
            DocumentEditor(chat: chat, doc: doc)
        }
        .sheet(isPresented: $preview.isPresent()) {
            if let url = preview {
                ProjectSheet(title: "Source", preferredHeight: 200) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(verbatim: url.host() ?? "").font(.headline)
                        Text(verbatim: url.absoluteString).textSelection(.enabled)
                        if let line = document?.body?.components(separatedBy: .newlines).first(where: { $0.contains(url.absoluteString) && $0 != url.absoluteString }) {
                            Text(verbatim: line).font(.callout).foregroundStyle(.secondary).lineLimit(6)
                        }
                    }
                } actions: { Link("Open in Browser", destination: url) }
            }
        }
        .task(id: loadKey) { await load() }
        .confirmationDialog("Restore this version?",
                            isPresented: $restore.isPresent(),
                            titleVisibility: .visible, presenting: restore) { choice in
            Button("Restore Version \(choice.selected)") {
                restoring = true
                Task {
                    if await chat.perform("restore_document", target: item.id, rev: choice.head, restore: choice.selected) != nil {
                        revision = nil
                        comparison = false
                    } else {
                        restoreFailed = true
                    }
                    restoring = false
                    attempt += 1
                }
            }
        } message: { _ in
            Text("This saves a new version and keeps the full history.")
        }
        .alert("Couldn’t restore this version", isPresented: $restoreFailed) {
            Button("OK") {}
        } message: { Text("Check the latest version and your connection.") }
        .fileExporter(isPresented: $export.isPresent(),
                      document: export, contentType: exportingPDF ? .pdf : .plainText,
                      defaultFilename: exportingPDF ? "Waddleby.pdf" : "Waddleby.md") { result in
            if case .failure = result { exportFailed = true }
        }
        .alert("Couldn’t export the document", isPresented: $exportFailed) { Button("OK") {} }
    }

    private func load() async {
        // A settings refresh must not blank a document or reset the reader's place.
        if document?.rev != (revision ?? latest.rev) { document = nil }
        failed = false
        do {
            let result = try await chat.api.document(item, revision: revision)
            guard !Task.isCancelled else { return }
            document = result
            if result.rev == 1 { comparison = false }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func page(_ doc: SavedDocument, edition: Int, body: String, scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: doc.title)
                .font(.title.bold())
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            AdaptivePair(spacing: 10, stacked: 12) { version(doc, edition: edition) } trailing: { if edition > 1 { mode } }
            if revision != nil {
                AdaptivePair(stacked: 8) { earlier } trailing: { restoreButton(edition) }
            } else if doc.updating == true {
                Label("An update is pending.", systemImage: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.secondary)
            } else if doc.outdated == true {
                Label("The plan changed. Review these details before using them.", systemImage: "clock.badge.exclamationmark")
                    .foregroundStyle(.secondary)
            }
            if failed {
                Label("Couldn’t refresh this version.", systemImage: "exclamationmark.triangle")
                Button("Try Again") { attempt += 1 }
            }
            if comparison && edition > 1 {
                Divider()
                DocumentChanges(chat: chat, current: doc, revision: edition)
                    .id(edition)
            } else {
                if revision == nil, let tables = doc.tables {
                    ForEach(tables.enumerated(), id: \.offset) { index, table in
                        Button("Explore table · " + table.header.prefix(3).joined(separator: " / "), systemImage: "tablecells") {
                            grid = Selection(id: index, doc: doc, table: table)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                readingBody(body, title: doc.title)
            }
            if let links = doc.links, !links.isEmpty {
                sourceLinks(links, added: doc.addedLinks ?? [])
            }
            if let retired = doc.removedLinks, !retired.isEmpty {
                DisclosureGroup("Sources removed in this version") {
                    ForEach(retired, id: \.self) { link in
                        Text(verbatim: link).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            if place == .overChat { Divider() }
            details(doc, scroll: scroll)
        }
        .frame(maxWidth: 680, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func readingBody(_ body: String, title: String) -> some View {
        // Keep possible links and table headers intact even if they match the title.
        let first = body.prefix { !$0.isNewline }
        let repeatsTitle = first == "# " + title && !first.contains(where: { "[<|".contains($0) })
        let content = repeatsTitle ? String(body.dropFirst(first.count)) : body
        if !content.isBlank {
            if place == .overChat { Divider() }
            DocumentBody(source: content, preview: { preview = $0 }).itemCard(place)
        }
    }

    private var earlier: some View {
        Label("Earlier version", systemImage: "clock.arrow.circlepath").foregroundStyle(.secondary)
    }

    private func restoreButton(_ edition: Int) -> some View {
        Button("Restore This Version…") {
            // Keep the revision that was shown when Restore was requested.
            restore = Restore(head: current, selected: edition)
        }
        .disabled(locked || failed)
    }

    private var mode: some View {
        PageTabs("Document view", selection: $comparison, [(false, "Read"), (true, "Changes")])
    }

    private func version(_ doc: SavedDocument, edition: Int) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) :
            AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if current > 1 {
                Picker("Version", selection: Binding(get: { edition }, set: { number in
                    revision = number == current ? nil : number
                    problem = false
                })) {
                    ForEach((1...current).reversed(), id: \.self) { number in
                        Text("Version \(number)").tag(number)
                    }
                }
                .labelsHidden().pickerStyle(.menu)
                .fixedSize(horizontal: !textSize.isAccessibilitySize, vertical: true)
                .disabled(restoring)
            } else {
                Text("Version 1").font(.subheadline.weight(.medium))
            }
            if let date = doc.saved {
                Text(date, format: .dateTime.month().day().year().hour().minute())
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var exportMenu: some View {
        Menu("Export", systemImage: "square.and.arrow.up") {
            Button("Save PDF…", systemImage: "doc.richtext") {
                guard let document, let body = document.body else { return }
                exportingPDF = true
                if let data = DocumentPDF.make(title: document.title, text: body) {
                    export = ExportedFile(data)
                } else { exportFailed = true }
            }
            Button("Save Markdown…", systemImage: "doc.plaintext") {
                guard let body = document?.body else { return }
                exportingPDF = false
                export = ExportedFile(Data(body.utf8))
            }
        }
        .disabled(document?.body == nil)
        .help("Export this version")
    }

    private func sourceLinks(_ links: [String], added: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Divider().padding(.bottom, 10)
            Text("Sources").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(links, id: \.self) { link in
                if let url = URL.externalHTTPS(link), let host = url.host() {
                    Button { preview = url } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                if added.contains(link) { Text("New").font(.caption.bold()) }
                                Text(verbatim: host).fontWeight(.medium)
                                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                if !url.path().isEmpty {
                                    Text(verbatim: url.path()).font(.callout).foregroundStyle(.secondary)
                                        .lineLimit(2).truncationMode(.middle)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.borderless).help(link)
                    .accessibilityHint("Shows the full address before opening it in a browser.")
                }
            }
        }
    }

    private func details(_ doc: SavedDocument, scroll: ScrollViewProxy) -> some View {
        let reason = switch doc.source {
        case "owner": "Edited by you"
        case "research": "Web research"
        case "decision": "Project decision"
        case "request": "Requested review"
        case "restore": "Restored version"
        case "note": "Project update"
        case "monitor": "Monitor result"
        case "result": "Completed task"
        default: "Conversation"
        }
        let editable = revision == nil && doc.following != nil &&
            chat.workspace?.topics.contains { $0.id == doc.topicId && !$0.archived } == true
        return ProjectDisclosure(scroll: scroll) {
            VStack(alignment: .leading, spacing: 12) {
                ProjectField("Source", reason)
                if doc.source == "decision",
                   let fact = chat.workspace?.projectDecisions?.first(where: { $0.messageId == doc.sourceId && $0.topicId == doc.topicId }) {
                    Text(verbatim: fact.detail).font(.callout).foregroundStyle(.secondary)
                }
                if revision == nil, let checked = doc.checked {
                    ProjectField("Last checked", checked.dayAndTime)
                }
                if editable {
                    Toggle(doc.research == true ? "Follow revised searches" : "Keep updated with this topic",
                           isOn: Binding(get: { doc.following == true }, set: { enabled in
                        perform(enabled ? "follow_document" : "freeze_document", on: doc)
                    }))
                    #if os(iOS)
                    .toggleStyle(.switch)
                    #endif
                    .disabled(locked || failed)
                    if doc.following == true, doc.research != true {
                        if chat.reviewsPaused { Text("Background work is off. Checks will wait.").font(.callout).foregroundStyle(.secondary) }
                        Button("Check for Updates") { perform("refresh_document", on: doc) }
                            .disabled(doc.updating == true || chat.reviewsPaused || locked || failed)
                    }
                    if problem { Text("Couldn’t update this. Check the latest version.").foregroundStyle(.secondary) }
                }
            }
            .padding(.top, 12)
        } label: {
            let title = Text("Document Details").foregroundStyle(Color.primary)
            let status = Text(doc.following == true ? "Updates on" : "Updates off")
                .font(.subheadline).foregroundStyle(Color.secondary)
            AdaptivePair(stacked: 3, gap: 10) { title } trailing: { if editable { status } }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
    }

    private func perform(_ action: String, on doc: SavedDocument) {
        Task {
            problem = await chat.perform(action, target: doc.id, rev: doc.rev) == nil
            attempt += 1
        }
    }
}

/// Measure wrapping at the column limit even when a horizontal scroll view
/// proposes an unspecified width. Grid needs this height before placing rows.
private struct TableCell: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(.init(width: min(proposal.width ?? limit, limit), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .init(bounds.size))
    }
}

private struct DocumentSelection: ViewModifier {
    let inChat: Bool
    func body(content: Content) -> some View {
        if inChat { content } else { content.textSelection(.enabled) }
    }
}

struct DocumentBody: View {
    let source: String
    var inChat = false
    /// A result names its pages in the text and has no list of sources.
    var links = false
    var preview: ((URL) -> Void)?
    @Environment(\.dynamicTypeSize) private var textSize

    private func inline(_ value: String) -> Text {
        if var formatted = try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            // Keep links in the explicit source list, with their real destination.
            if inChat, !links { formatted.link = nil }
            return Text(formatted)
        }
        return Text(verbatim: value)
    }

    private func table(_ columns: [DocumentBlock.Column], _ rows: [[String]]) -> some View {
        let grid = Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                GridRow(alignment: .firstTextBaseline) {
                    ForEach(columns.indices, id: \.self) { column in
                        let align: (column: HorizontalAlignment, text: TextAlignment) = switch columns[column] {
                        case .leading: (.leading, .leading)
                        case .center: (.center, .center)
                        case .trailing: (.trailing, .trailing)
                        }
                        TableCell(limit: inChat ? 240 : 360) {
                            inline(rows[row][column])
                                .fontWeight(row == 0 ? .semibold : nil)
                                .monospacedDigit()
                                .multilineTextAlignment(align.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityLabel(row == 0 || rows[row][column].isEmpty ? inline(rows[row][column]) : Text("\(inline(rows[0][column])): \(inline(rows[row][column]))"))
                                .accessibilityAddTraits(row == 0 ? .isHeader : [])
                        }
                        .padding(.vertical, inChat ? 5 : 8)
                        .gridColumnAlignment(align.column)
                    }
                }
                if row < rows.count - 1 { Divider().gridCellUnsizedAxes(.horizontal) }
            }
        }
        .padding(.horizontal, 12)
        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 10))
        return Group {
            if columns.count == 1 || (columns.count == 2 && !textSize.isAccessibilitySize) {
                grid
            } else {
                ScrollView(.horizontal) { grid }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
    }

    var body: some View {
        let blocks = DocumentBlock.parse(source)
        VStack(alignment: .leading, spacing: inChat ? 6 : 14) {
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case let .table(columns, rows):
                    table(columns, rows)
                case .code(let code):
                    Text(verbatim: code).font(.system(inChat ? .footnote : .callout, design: .monospaced))
                        .fixedSize(horizontal: false, vertical: true)
                case .lines(let rows):
                    VStack(alignment: .leading, spacing: inChat ? 3 : 5) {
                        ForEach(rows.indices, id: \.self) { row in
                            let line = rows[row]
                            let digits = line.prefix(while: { $0.isNumber })
                            if !digits.isEmpty, digits.count <= 3, line.dropFirst(digits.count).hasPrefix(". ") {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(String(digits) + ".").fontWeight(.medium).monospacedDigit()
                                    inline(String(line.dropFirst(digits.count + 2)))
                                }
                            } else if line.hasPrefix("# ") {
                                inline(String(line.dropFirst(2))).font(inChat ? .headline : .title2.bold())
                                    .accessibilityAddTraits(.isHeader)
                                    .padding(.top, inChat || row == 0 ? 0 : 12)
                            } else if line.hasPrefix("## ") || line.hasPrefix("### ") {
                                inline(String(line.drop(while: { $0 == "#" || $0 == " " })))
                                    .font(!inChat && line.hasPrefix("## ") ? .title3.weight(.semibold) : .headline)
                                    .accessibilityAddTraits(.isHeader)
                                    .padding(.top, inChat || row == 0 ? 0 : 8)
                            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                                HStack(alignment: .firstTextBaseline) { Text("•").accessibilityHidden(true); inline(String(line.dropFirst(2))) }
                            } else {
                                inline(line)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: inChat ? nil : .infinity, alignment: .leading)
        .modifier(DocumentSelection(inChat: inChat))
        .lineSpacing(inChat ? 1 : 3)
        .environment(\.openURL, OpenURLAction { url in
            guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil,
                  url.user() == nil, url.password() == nil else { return .discarded }
            if let preview { preview(url); return .handled }
            #if os(iOS)
            // The page opens over the app with its real address on top.
            if links { return .systemAction(url, prefersInApp: true) }
            #endif
            return .systemAction
        })
    }
}

