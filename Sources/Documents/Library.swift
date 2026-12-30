import SwiftUI

private enum ArtifactKind: String, CaseIterable {
    case docs = "Docs", slides = "Slides", data = "Data", images = "Images", files = "Files"

    var symbol: String {
        switch self {
        case .docs: "doc.text"
        case .slides: "rectangle.on.rectangle.angled"
        case .data: "tablecells"
        case .images: "photo"
        case .files: "folder"
        }
    }
    var color: Color {
        switch self {
        case .docs: .purple
        case .slides: .orange
        case .data: .green
        case .images: .pink
        case .files: .secondary
        }
    }
    static func classify(_ file: SharedFile) -> Self {
        if file.kind == "image" { return .images }
        switch (file.name as NSString).pathExtension.lowercased() {
        case "pptx", "ppt", "key", "odp": return .slides
        case "csv", "tsv", "xlsx", "xls", "numbers", "ods", "json": return .data
        case "pdf", "doc", "docx", "rtf", "txt", "md", "pages", "odt": return .docs
        case "png", "webp", "jpg", "jpeg", "gif", "heic": return .images
        default: return .files
        }
    }
}

/// Every document and file from every conversation.
struct ArtifactLibrary: View {
    let chat: ServerChat
    @Environment(\.dynamicTypeSize) private var type
    @State private var query = ""
    @State private var kind: ArtifactKind?
    /// Only a server that includes the shared browser.
    @State private var hasBrowser = false
    @State private var byName = false

    private func category(_ value: ArtifactKind) -> some View {
        let selected = kind == value
        return Button { kind = selected ? nil : value } label: {
            VStack(spacing: 5) {
                Image(systemName: value.symbol).font(.title3).foregroundStyle(selected ? Color.white : value.color)
                    .frame(width: 44, height: 44)
                    .background(selected ? AnyShapeStyle(value.color) : AnyShapeStyle(Color.card), in: .rect(cornerRadius: 12, style: .continuous))
                Text(value.rawValue).font(.footnote).fontWeight(selected ? .semibold : .regular).lineLimit(1)
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(selected ? "Show all artifacts" : "Show " + value.rawValue.lowercased())
    }

    private func matches(_ title: String, _ topic: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) || chat.topicTitle(topic).localizedStandardContains(query)
    }

    @ViewBuilder private func results(_ workspace: ChatWorkspace) -> some View {
        let found = (workspace.documents ?? []).filter {
            (kind == nil || kind == .docs) && matches($0.title, $0.topicId)
        }
        let shared = (workspace.files ?? []).filter {
            (kind == nil || kind == ArtifactKind.classify($0)) && matches($0.name, $0.topicId)
        }
        let docs = byName ? found.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : found
        let files = byName ? shared.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : shared
        if docs.isEmpty && files.isEmpty {
            Section {
                Group {
                    if !query.isEmpty {
                        ContentUnavailableView.search(text: query)
                    } else if let kind {
                        ContentUnavailableView("No \(kind.rawValue.lowercased()) yet", systemImage: kind.symbol)
                    } else {
                        ContentUnavailableView("No artifacts yet", systemImage: "square.stack.3d.up")
                    }
                }
                .frame(maxWidth: .infinity)
                .decisionRow()
            }
        }
        if !docs.isEmpty {
            Section("Saved documents") {
                ForEach(docs) { DocumentButton(chat: chat, item: $0) }
            }
        }
        if !files.isEmpty {
            Section("Shared files") {
                ForEach(files) { AttachmentButton(chat: chat, file: $0) }
            }
        }
    }

    var body: some View {
        WorkList {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: type.isAccessibilitySize ? 3 : ArtifactKind.allCases.count), spacing: 12) {
                    ForEach(ArtifactKind.allCases, id: \.self) { category($0) }
                }
                .decisionRow()
                if chat.readProblem != nil {
                    Label(chat.waiting("Reconnecting.") + " Artifacts may be out of date.", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.secondary)
                }
            }
            if let work = chat.workspace { results(work) }
            else if chat.readProblem == nil { ProgressView("Loading artifacts…") }
            if kind == nil && query.isEmpty {
                Section {
                    NavigationLink(value: AppsRoute()) {
                        ProjectRow(title: "Linked Apps", note: "", icon: "square.grid.2x2",
                                   showsDisclosure: ProjectRow.linksNeedChevron)
                    }
                    .rowLink()
                    if hasBrowser { BrowserRow(chat: chat) }
                    NavigationLink(value: TravelRoute()) {
                        ProjectRow(title: "Places & Travel", note: "", icon: "map",
                                   showsDisclosure: ProjectRow.linksNeedChevron)
                    }
                    .rowLink()
                }
            }
        }
        .navigationTitle("Artifacts")
        .task { hasBrowser = await chat.api.browserAvailable() }
        .pageSearch(text: $query, prompt: "Search by name or topic")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort", selection: $byName) {
                        Text("Recent").tag(false)
                        Text("Name").tag(true)
                    }.pickerStyle(.inline)
                }
                .menuIndicator(.hidden)
                .help("Sort artifacts")
            }
        }
    }
}

struct LinkedAppsView: View {
    let chat: ServerChat
    @Environment(\.scenePhase) private var phase
    @State private var catalog: AppCatalog?
    @State private var failed = false
    @State private var retry = 0
    @State private var search = ""

    private func settings(_ service: String = "", profile: String = "") -> URL {
        var url = URLComponents(url: chat.account.origin, resolvingAgainstBaseURL: false)
        url?.fragment = ["settings", "connectors", service, profile].filter { !$0.isEmpty }.joined(separator: "/")
        return url?.url ?? chat.account.origin
    }

    @ViewBuilder private func setupRows(_ setup: AppCatalog.Setup) -> some View {
        let profiles = setup.profiles.filter { !$0.connected }
        if search.isEmpty || setup.title.localizedStandardContains(search)
            || profiles.contains(where: { $0.label.localizedStandardContains(search) }) {
            VStack(alignment: .leading, spacing: 10) {
                Label(setup.title, systemImage: setup.symbol).font(.headline)
                Text(setup.description).foregroundStyle(.secondary)
                if !setup.warning.isEmpty {
                    FormIssue(setup.warning)
                }
                if setup.authorization == "pending" {
                    Text("Sign-in unavailable. Saved profiles stay inactive.").font(.callout).foregroundStyle(.secondary)
                } else if setup.authorization == "login" {
                    Text("Scan the QR code in web settings to sign in.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(profiles) { profile in
                    Divider()
                    Link(destination: settings(setup.service, profile: profile.id)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: profile.label).font(.body.weight(.medium))
                                Text(verbatim: profile.summary).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                        }.contentShape(.rect)
                    }
                }
                if setup.authorization == "oauth" {
                    Link(destination: settings(setup.service)) {
                        Label("Sign in with \(setup.title)", systemImage: "arrow.up.right.square")
                    }
                    .accessibilityHint("Opens web settings in your browser.")
                } else if setup.authorization == "login" {
                    Link(destination: settings(setup.service, profile: profiles.count == 1 ? profiles[0].id : "")) {
                        Label("Sign in with \(setup.title)", systemImage: "arrow.up.right.square")
                    }
                    .accessibilityHint("Opens web settings in your browser to show a QR code.")
                } else {
                    Link("Open web settings", destination: settings(setup.service))
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
        }
    }

    private func appRow(_ app: AppCatalog.Entry) -> some View {
        HStack(spacing: 14) {
            Image(systemName: app.symbol).font(.title2).foregroundStyle(.tint)
                .frame(width: 40, height: 40).background(.quaternary, in: .rect(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: app.title).font(.headline)
                Text(verbatim: app.label).foregroundStyle(.secondary)
                if let warning = app.warning { Text(warning).font(.callout).foregroundStyle(.secondary) }
                if app.events == true { Label("Live updates", systemImage: "bolt").font(.callout) }
                if let issue = app.issue {
                    Text(issue == "service_disabled" ? "Enable the API in Google Cloud" : issue == "sign_in" ? "Sign in again" : "Access denied").foregroundStyle(.orange)
                } else if app.tools == 0 {
                    Text("Discover tools in web settings").foregroundStyle(.secondary)
                } else {
                    Text("\(app.reads) allowed, \(app.review) ask first, \(app.tools - app.reads - app.review) blocked")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if app.poll {
                Label("Auto-checks", systemImage: "arrow.triangle.2.circlepath").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 5)
    }

    var body: some View {
        WorkList {
            if failed {
                Section {
                    Label(catalog == nil ? "Couldn’t load your apps. Check your connection."
                          : "Couldn’t refresh linked apps. Showing the last known status.", systemImage: "wifi.exclamationmark")
                }
            }
            if let catalog {
                let items = catalog.items.filter {
                    search.isEmpty || $0.title.localizedStandardContains(search) || $0.label.localizedStandardContains(search)
                }
                if items.isEmpty && catalog.setups?.isEmpty != false {
                    Section {
                        Group {
                            if catalog.items.isEmpty {
                                ContentUnavailableView("No apps linked", systemImage: "square.grid.2x2",
                                    description: Text(catalog.settings ? "Choose Manage apps to connect an account." : "Web settings are disabled on this server."))
                            } else {
                                ContentUnavailableView.search(text: search)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .decisionRow()
                    }
                }
                if !items.isEmpty {
                    Section("Linked accounts") { ForEach(items) { appRow($0) } }
                }
                if catalog.settings {
                    Section { Link(destination: settings()) { Label("Manage apps", systemImage: "arrow.up.right.square") } }
                }
                if let setups = catalog.setups, !setups.isEmpty {
                    Section("Set up apps") { ForEach(setups) { setupRows($0) } }
                }
            } else if !failed {
                ProgressView("Loading apps…")
            }
        }
        .navigationTitle("Linked Apps").inlineTitle()
        .pageSearch(text: $search, prompt: "Search apps and accounts")
        .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { retry += 1 } }
        .onChange(of: phase) { if phase == .active { retry += 1 } }
        .task(id: retry) {
            do {
                let result = try await chat.api.apps()
                guard !Task.isCancelled else { return }
                catalog = result
                failed = false
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
