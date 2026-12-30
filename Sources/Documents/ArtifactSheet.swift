import SwiftUI
import MapKit

struct ArtifactSheet: View {
    let chat: ServerChat
    let document: SavedDocument
    let table: SavedDocument.Sheet
    let saved: () -> Void
    @State private var rows: [[String]]
    @State private var query = ""
    @State private var column: Int?
    @State private var ascending = true
    @State private var problem = false
    @State private var showMap = false
    @State private var confirming = false
    @Environment(\.dismiss) private var dismiss

    init(chat: ServerChat, document: SavedDocument, table: SavedDocument.Sheet, saved: @escaping () -> Void) {
        self.chat = chat
        self.document = document
        self.table = table
        self.saved = saved
        _rows = State(initialValue: table.rows)
    }

    private var visible: [Int] {
        let ids = rows.indices.filter { query.isEmpty || rows[$0].joined(separator: " ").localizedStandardContains(query) }
        guard let column else { return ids }
        return ids.sorted { a, b in
            let l = rows[a][column], r = rows[b][column]
            if let x = amount(l), let y = amount(r) { return ascending ? x < y : x > y }
            return l.localizedStandardCompare(r) == (ascending ? .orderedAscending : .orderedDescending)
        }
    }

    private func amount(_ value: String) -> Decimal? {
        guard value.utf8.count <= 24, value.wholeMatch(of: /^-?[0-9]+(?:\.[0-9]+)?$/) != nil else { return nil }
        return Decimal(sent: value)
    }

    private func map(_ address: String) -> URL? {
        guard !address.isEmpty else { return nil }
        return URL(string: "https://maps.apple.com/")?.appending(queryItems: [URLQueryItem(name: "q", value: address)])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(document.title).font(.headline)
                Spacer()
                Button("Close") {
                    if rows != table.rows { confirming = true } else { dismiss() }
                }.confirmationDialog("Discard unsaved changes?", isPresented: $confirming) {
                    Button("Discard", role: .destructive) { dismiss() }
                }
            }
            SearchField("Filter rows", text: $query)
            let ids = visible
            if let latitude = table.header.firstIndex(where: { $0.lowercased() == "latitude" }),
               let longitude = table.header.firstIndex(where: { $0.lowercased() == "longitude" }) {
                Toggle("Show visible stops in Maps", isOn: $showMap)
                if showMap {
                    Map {
                        ForEach(ids, id: \.self) { index in
                            if let lat = Double(rows[index][latitude]), let lon = Double(rows[index][longitude]),
                               (-90...90).contains(lat), (-180...180).contains(lon) {
                                Marker(rows[index][0], coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                            }
                        }
                    }.frame(height: 185).id(ids)
                }
            }
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        ForEach(table.header.indices, id: \.self) { c in
                            Button {
                                ascending = column == c ? !ascending : true
                                column = c
                            } label: {
                                Label(table.header[c], systemImage: column == c ? (ascending ? "arrow.up" : "arrow.down") : "arrow.up.arrow.down")
                            }.buttonStyle(.borderless)
                        }
                    }
                    ForEach(ids, id: \.self) { r in
                        GridRow {
                            ForEach(table.header.indices, id: \.self) { c in
                                HStack {
                                    TextField(table.header[c], text: $rows[r][c])
                                        .softField().frame(width: 160)
                                    if ["place","location","address"].contains(table.header[c].lowercased()), let url = map(rows[r][c]) {
                                        Link(destination: url) { Image(systemName: "map").accessibilityLabel("Open in Maps") }
                                    }
                                }
                            }
                        }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(table.header.indices, id: \.self) { c in
                            let amounts = ids.compactMap { amount(rows[$0][c]) }
                            if !ids.isEmpty && amounts.count == ids.count {
                                if !["latitude","longitude"].contains(table.header[c].lowercased()) {
                                    VStack(alignment: .leading) {
                                        Text("Σ " + amounts.reduce(Decimal.zero,+).formatted()).bold().monospacedDigit()
                                        if let lo = amounts.min(), let hi = amounts.max(), lo != hi {
                                            Text(lo.formatted() + " – " + hi.formatted()).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            } else { Text("") }
                        }
                    }
                }
            }
            if problem { Text("Couldn’t save. Keep your edits and check the latest version.").foregroundStyle(.red) }
            HStack {
                Text("\(ids.count) rows · Totals use visible numbers").foregroundStyle(.secondary).font(.caption)
                Spacer()
                Button("Save version") { save() }
                    .disabled(rows == table.rows || chat.changingWork || rows.joined().contains { $0.contains(where: { $0 == "|" || $0 == "\\" || $0.isNewline }) })
            }
        }.padding(20)
        #if os(macOS)
        .frame(minWidth: 600, idealWidth: 780, minHeight: 360, idealHeight: 500)
        #endif
        .interactiveDismissDisabled(rows != table.rows)
    }

    private func save() {
        var lines = (document.editableBody ?? document.body ?? "").components(separatedBy: "\n")
        guard table.first >= 0, table.first + rows.count <= lines.count else { problem = true; return }
        for id in rows.indices where rows[id] != table.rows[id] {
            lines[table.first + id] = "| " + rows[id].joined(separator: " | ") + " |"
        }
        Task {
            if await chat.perform("edit_document", target: document.id, rev: document.rev, title: document.title,
                                  answer: lines.joined(separator: "\n")) != nil {
                saved()
                dismiss()
            } else { problem = true }
        }
    }
}

