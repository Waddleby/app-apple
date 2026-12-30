import SwiftUI

/// One link: what it is, one short line about it, and its value. The whole row opens the choices.
private struct LinkRow<Choices: View>: View {
    let icon, title, note, value: String
    @ViewBuilder let choices: Choices
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var tile: CGFloat = 30

    var body: some View {
        Menu { choices } label: {
            let stacked = textSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tint)
                        .frame(width: tile, height: tile)
                        .background(.tint.opacity(0.13), in: .rect(cornerRadius: tile * 0.27))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: title).foregroundStyle(.primary)
                        if !note.isEmpty { Text(verbatim: note).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .lineLimit(stacked ? nil : 1)
                }
                if !stacked { Spacer(minLength: 4) }
                HStack(spacing: 5) {
                    Text(verbatim: value).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                }
                .foregroundStyle(.secondary)
                .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(title).accessibilityValue([value, note].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// The web settings show the same page as "What Pip has linked".
struct LinkedOverview: View {
    let chat: ServerChat
    @Environment(Model.self) private var model
    @State private var facts: LinkedFacts?
    @State private var names: [String: AppCatalog.Entry] = [:]
    @State private var failed = false
    @State private var retry = 0
    @State private var editing: AccountDraft?

    private static let days: [String: (title: String, icon: String)] = [
        "work": ("Workday", "briefcase"), "ordinary": ("Ordinary day", "sun.max"), "busy": ("Busy day", "bolt"),
        "off": ("Day off", "cup.and.saucer"), "weekend": ("Weekend", "sun.max"), "travel": ("Travel day", "airplane"),
        "vacation": ("Vacation", "beach.umbrella"), "returning": ("Back from vacation", "arrow.uturn.left")
    ]
    private static let deliveries = [
        ("brief", "Morning brief"), ("sunday", "Sunday brief"), ("important", "Important only"), ("important_sunday", "Important, then Sunday")
    ]

    var body: some View {
        SettingsForm {
            if failed {
                Section {
                    Label("Couldn’t load what \(model.name) has linked.", systemImage: "wifi.exclamationmark")
                    Button("Try Again") { retry += 1 }
                }
            } else if let facts {
                Section { today(facts.day) } footer: { Text("A change applies until midnight.") }
                if !facts.accounts.isEmpty {
                    Section { ForEach(facts.accounts) { account($0) } } header: { Text("Accounts") }
                }
            } else {
                Section { ProgressView("Loading…") }
            }
            senders
            delivery
            topics
            if let workspace = chat.workspace, [workspace.people?.isEmpty, workspace.knowledge?.isEmpty, workspace.matterNodes?.isEmpty].contains(false) {
                Section("People and Projects") { PeopleAndProjects(chat: chat, workspace: workspace) }
            }
        }
        .disabled(model.readOnly || chat.changingWork)
        .sheet(item: $editing) { AccountAreaEditor(chat: chat, draft: $0) { Task { await load() } } }
        .navigationTitle("Linked").inlineTitle()
        .task(id: retry) { await load() }
    }

    // Senders, delivery and topics are part of the workspace and stay current by themselves.
    @ViewBuilder private var senders: some View {
        if let matches = chat.workspace?.notificationAreas, !matches.isEmpty {
            Section("Senders") {
                ForEach(matches) { match in
                    LinkRow(icon: "person", title: match.label, note: name(of: match.source), value: areaTitle(match.area)) {
                        removal("clear_notification_area", of: match.id, rev: chat.workspace?.attention?.rev)
                    }
                }
            }
        }
    }

    @ViewBuilder private var delivery: some View {
        if let rules = chat.workspace?.deliveryRules, !rules.isEmpty {
            Section("Delivery") {
                ForEach(rules) { rule in
                    LinkRow(icon: "tray", title: name(of: rule.connector),
                            note: ["updates": "Software updates", "repairs": "Repairs"][rule.scope] ?? "All updates",
                            value: Self.deliveries.first { $0.0 == rule.delivery }?.1 ?? rule.delivery.capitalized) {
                        Picker("Delivery", selection: Binding { rule.delivery } set: { choice in
                            Task { await chat.perform("edit_delivery", target: rule.id, rev: rule.rev, status: choice) }
                        }) {
                            ForEach(Self.deliveries, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                        removal("edit_delivery", of: rule.id, rev: rule.rev, status: "default")
                    }
                }
            }
        }
    }

    @ViewBuilder private var topics: some View {
        if let links = chat.workspace?.links, !links.isEmpty {
            Section("Topics") {
                ForEach(links) { link in
                    LinkRow(icon: ["person": "person", "place": "mappin"][link.kind] ?? "folder", title: link.title,
                            note: link.inactive == true ? "Account not connected" : link.reference == link.title ? "" : link.reference,
                            value: chat.topicTitle(link.topicId)) {
                        removal("forget_link", of: link.id, rev: link.rev)
                    }
                }
            }
        }
    }

    private func removal(_ action: String, of id: String, rev: Int?, status: String? = nil) -> some View {
        Button("Remove", systemImage: "trash", role: .destructive) {
            guard let rev else { return }
            Task { await chat.perform(action, target: id, rev: rev, status: status) }
        }
    }

    private func today(_ day: LinkedFacts.Day) -> some View {
        let note = switch day.origin {
        case "owner": "Set by you"
        case "calendar": day.detail ?? "From your calendar"
        case "holiday": "Public holiday"
        case "previous": "After your vacation"
        default: "From your work hours"
        }
        let shown = Self.days[day.mode] ?? (day.mode.capitalized, "sun.max")
        return LinkRow(icon: shown.icon, title: "Today", note: note, value: shown.title) {
            picker(value: day.origin == "owner" ? day.mode : "auto",
                   options: ["work", "busy", "off", "travel", "vacation"].map { ($0, Self.days[$0]?.title ?? $0) }) {
                AttentionEdit(mode: "today", area: $0)
            }
        }
    }

    private func account(_ link: LinkedFacts.Account) -> some View {
        let app = names[link.id]
        let origin = ["owner": "set by you", "learned": "learned by \(model.name)"][link.origin]
        let own = link.repositories?.count ?? 0
        let repositories = own == 0 ? nil : own == 1 ? "1 repository" : "\(own) repositories"
        let used = [link.area] + (link.repositories ?? []).map(\.area)
        let areas = Set(["work", "personal"] + chat.areaKeys + used.filter { !$0.isEmpty }).sorted()
        let edit = { (creating: Bool) in
            editing = AccountDraft(link: link, title: app.map { "\($0.title) · \($0.label)" } ?? name(of: link.id), areas: areas, creating: creating)
        }
        return LinkRow(icon: app?.symbol ?? "app", title: app?.title ?? name(of: link.id),
                       note: [app?.label, origin, repositories].compactMap { $0 }.joined(separator: ", "),
                       value: link.area.isEmpty ? link.origin == "owner" ? "No area" : "Not set" : areaTitle(link.area)) {
            picker(value: link.origin == "owner" ? "area:" + link.area : "auto",
                   options: areas.map { ("area:" + $0, areaTitle($0)) } + [("area:", "No area")]) {
                $0 == "auto" ? AttentionEdit(mode: "auto_account", account: link.id)
                    : AttentionEdit(mode: "account", account: link.id, area: String($0.dropFirst(5)))
            }
            Divider()
            Button("New Area…", systemImage: "plus") { edit(true) }
            if link.repositories != nil {
                Button("Repositories…", systemImage: "chevron.left.forwardslash.chevron.right") { edit(false) }
            }
        }
    }

    /// Lets Pip decide, or fixes one choice.
    private func picker(value: String, options: [(String, String)], edit: @escaping (String) -> AttentionEdit) -> some View {
        Picker("Choice", selection: Binding(get: { value }, set: { choice in
            guard choice != value, let rev = chat.workspace?.attention?.rev else { return }
            Task {
                await chat.perform("set_attention", rev: rev, attention: edit(choice))
                await load()
            }
        })) {
            Text("Let \(model.name) decide").tag("auto")
            Divider()
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.inline).labelsHidden()
    }

    /// One Google sign-in backs several services, so only its label fits all of them.
    private func name(of source: String) -> String {
        let known = names.values.filter { $0.id == source || $0.id.hasPrefix(source + ".") }
        if let app = known.first { return known.count > 1 ? app.label : "\(app.title) · \(app.label)" }
        return chat.workspace?.connections?.first { $0.id == source }?.name ?? sourceName(String(source.prefix { $0 != "_" }))
    }

    private func load() async {
        do {
            let page = try await chat.api.linked()
            guard !Task.isCancelled else { return }
            names = Dictionary(page.apps.items.map { ($0.id, $0) }) { first, _ in first }
            facts = page.linked
            failed = false
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
