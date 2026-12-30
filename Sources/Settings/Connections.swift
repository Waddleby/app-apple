import SwiftUI

private extension ConnectorHealth {
    struct Look {
        let label: String
        var symbol = "exclamationmark.triangle.fill"
        var color = Color.orange
        var guidance: String?
    }

    var look: Look {
        switch status {
        case "online": Look(label: "Connected", symbol: "checkmark.circle.fill", color: .green)
        case "starting": Look(label: "Connecting", symbol: "clock", color: .secondary, guidance: "Waiting for the first update.")
        case "offline": Look(label: "Not responding", guidance: "Check that the connector is running on your server.")
        case "partial": Look(label: "Partial sync", guidance: "Some changes may be missing.")
        case "delayed": Look(label: "Out of date", guidance: "Connected, but there’s no fresh data.")
        case "read_failed": Look(label: "Read failed", guidance: "Check the token and access settings on your server.")
        default: Look(label: "Unknown")
        }
    }
}

struct Connections: View {
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @Environment(Model.self) private var model

    var body: some View {
        content
            .navigationTitle("Connections").inlineTitle()
            #if os(iOS)
            // On Mac a toolbar item here would land between the settings tabs. A button below the list opens Linked Apps there.
            .toolbar {
                if let chat = model.server {
                    ToolbarItem {
                        NavigationLink { PlacesAndTravel(chat: chat) } label: {
                            Label("Places & Travel", systemImage: "map")
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink { LinkedAppsView(chat: chat) } label: {
                            Label("Linked Apps", systemImage: "square.grid.2x2")
                        }
                    }
                }
            }
            #endif
            .task {
                guard let chat = model.server else { return }
                while !Task.isCancelled {
                    await chat.refresh()
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
    }

    @ViewBuilder private var content: some View {
        if let chat = model.server {
            if let items = chat.workspace?.connections, !items.isEmpty {
                list(items, of: chat)
            } else if let problem = chat.readProblem {
                ContentUnavailableView("Status unavailable", systemImage: "wifi.exclamationmark",
                    description: Text(problem == .unavailable ? "Waddleby will retry automatically." : problem.rawValue))
            } else if chat.workspace != nil {
                ContentUnavailableView("No connections enabled", systemImage: "link",
                    description: Text("Connect an app in web settings."))
            } else {
                ProgressView("Loading connections…")
            }
        } else {
            ContentUnavailableView("Connect to your server", systemImage: "server.rack",
                description: Text("Open Server in Settings to connect."))
        }
    }

    private func list(_ items: [ConnectorHealth], of chat: ServerChat) -> some View {
        Form {
            if let problem = chat.readProblem {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Showing the last known status")
                        Text(problem == .unavailable ? "Reconnecting to your server…" : problem.rawValue)
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "wifi.exclamationmark")
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                ForEach(items) { ConnectionRow(item: $0, detail: detail($0, among: items)) }
            } footer: {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Change accounts and permissions in web settings.")
                    #if os(macOS)
                    Button("Open Linked Apps") {
                        model.select(.apps)
                        openWindow(id: "waddleby")
                    }
                    #endif
                }
            }
        }
        .formStyle(.grouped)
        .refreshable { await chat.refresh() }
    }

    /// Two accounts of one service can share a name. Say which is which by what differs,
    /// and by ID when nothing else does.
    private func detail(_ item: ConnectorHealth, among items: [ConnectorHealth]) -> String? {
        let same = items.filter { $0.name == item.name }
        guard same.count > 1 else { return nil }
        func summary(_ row: ConnectorHealth) -> String {
            [row.area?.capitalized, row.reads].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
        let own = summary(item)
        return same.contains { $0.id != item.id && summary($0) == own } ? [own, "ID ends in \(item.id.suffix(4))"].filter { !$0.isEmpty }.joined(separator: ", ") : own
    }
}

private struct ConnectionRow: View {
    let item: ConnectorHealth
    let detail: String?

    var body: some View {
        let look = item.look
        DisclosureGroup {
            if let note = look.guidance { Text(note).font(.callout) }
            if let area = item.area, !area.isEmpty { LabeledContent("Area", value: area.capitalized) }
            LabeledContent("Last successful read", value: item.readAt.map(time) ?? "No successful read")
            if let date = item.seenAt { LabeledContent("Last check-in", value: time(date)) }
            if let date = item.since {
                LabeledContent("Problem since", value: time(date))
            } else if let date = item.recoveredAt {
                LabeledContent("Recovered", value: time(date))
            }
            if item.gaps > 0 { LabeledContent("Recorded sync gaps", value: item.gaps, format: .number) }
            if let reads = item.reads { LabeledContent("Read scope", value: reads) }
        } label: {
            LabeledContent {
                Label {
                    Text(look.label).foregroundStyle(.primary)
                } icon: {
                    Image(systemName: look.symbol).foregroundStyle(look.color)
                }
                .labelStyle(.titleAndIcon)
                .font(.callout)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).foregroundStyle(Color.primary)
                    if let detail { Text(verbatim: detail).font(.callout).foregroundStyle(.secondary) }
                }
            }
        }
        .labeledContentStyle(DetailFieldStyle(spacing: 8))
        #if os(macOS)
        .disclosureGroupStyle(ConnectionRowStyle())
        #endif
    }

    private func time(_ date: Date) -> String { date.dayAndTime }
}

#if os(macOS)
private struct ConnectionRowStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.forward")
                        .font(.caption.bold())
                        .frame(width: 10)
                        .accessibilityHidden(true)
                    configuration.label
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    configuration.content
                }
                .padding(.leading, 28)
                .padding([.trailing, .bottom], 12)
            }
        }
        // The grouped Mac form insets custom rows on all four sides.
        .padding(-10)
    }
}
#endif
