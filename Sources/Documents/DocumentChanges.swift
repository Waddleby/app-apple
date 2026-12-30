import SwiftUI

/// Pair the old and new text at each change so independent decisions remain
/// understandable. A long report falls back to a single changed span.
struct EditionDiff: Sendable {
    struct Change: Identifiable, Sendable {
        let id: Int
        let context: String?
        let removed: [String]
        let added: [String]
    }

    let changes: [Change]

    @concurrent static func compare(old: String, new: String) async throws -> EditionDiff {
        try Task.checkCancellation()
        return EditionDiff(old: old, new: new)
    }

    nonisolated init(old: String, new: String) {
        let before = old.components(separatedBy: .newlines)
        let after = new.components(separatedBy: .newlines)
        if before.count + after.count > 600 {
            let limit = min(before.count, after.count)
            var first = 0
            while first < limit && before[first] == after[first] { first += 1 }
            var last = 0
            while last < limit - first && before[before.count - last - 1] == after[after.count - last - 1] {
                last += 1
            }
            let removed = Array(before[first..<(before.count - last)])
            let added = Array(after[first..<(after.count - last)])
            changes = removed.isEmpty && added.isEmpty ? [] : [
                Change(id: 0, context: nil, removed: removed, added: added)
            ]
            return
        }

        let diff = after.difference(from: before)
        var deletions = Set<Int>()
        var insertions = Set<Int>()
        for edit in diff {
            switch edit {
            case .remove(let offset, _, _): deletions.insert(offset)
            case .insert(let offset, _, _): insertions.insert(offset)
            }
        }
        var result: [Change] = []
        var context: String?
        var i = 0, j = 0
        while i < before.count || j < after.count {
            let start = i, next = j
            while deletions.contains(i) { i += 1 }
            while insertions.contains(j) { j += 1 }
            if start != i || next != j {
                result.append(Change(id: result.count, context: context,
                                     removed: Array(before[start..<i]), added: Array(after[next..<j])))
                context = nil
            }
            // Everything outside the two sets is an unchanged line in both versions.
            guard i < before.count && j < after.count else { break }
            if before[i].hasPrefix("#") {
                let heading = before[i].drop(while: { $0 == "#" || $0 == " " })
                context = heading.isEmpty ? nil : String(heading)
            }
            i += 1
            j += 1
        }
        changes = result
    }
}

struct DocumentChanges: View {
    let chat: ServerChat
    let current: SavedDocument
    let revision: Int
    @State private var changes: EditionDiff?
    @State private var failed = false
    @State private var attempts = 0
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var pairedWidth: CGFloat = 480
    @State private var fitsColumns = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Changes since version \(revision - 1)").font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let changes {
                if changes.changes.isEmpty {
                    Text("The title and text are unchanged.").foregroundStyle(.secondary)
                }
                ForEach(changes.changes) { change in
                    if change.id > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 8) {
                        if let heading = change.context {
                            Text(verbatim: heading).font(.subheadline.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                        }
                        let paired = fitsColumns && !textSize.isAccessibilitySize &&
                            change.removed.count == 1 && change.added.count == 1 &&
                            change.removed[0].count < 48 && change.added[0].count < 48
                        let layout = paired ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) :
                            AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                        layout {
                            block(change.removed, label: "Removed", symbol: "minus.circle", color: .red)
                            block(change.added, label: "Added", symbol: "plus.circle", color: .green)
                        }
                    }
                }
            } else if failed {
                Text("Couldn’t load the previous version.").foregroundStyle(.secondary)
                Button { attempts += 1 } label: {
                    Text("Retry Comparison")
                        #if os(iOS)
                        .rowTapTarget()
                        #endif
                }
            } else {
                ProgressView("Comparing versions…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self, of: { [pairedWidth] proxy in proxy.size.width >= pairedWidth }) {
            fitsColumns = $0
        }
        .task(id: attempts) {
            failed = false
            do {
                let previous = try await chat.api.document(current, revision: revision - 1)
                let old = previous.title + "\n" + (previous.body ?? "")
                let new = current.title + "\n" + (current.body ?? "")
                let result = try await EditionDiff.compare(old: old, new: new)
                if !Task.isCancelled { changes = result }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    @ViewBuilder private func block(_ rows: [String], label: String, symbol: String, color: Color) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(label)
                } icon: {
                    Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.medium))
                let content = rows.map { $0.isEmpty ? "↵" : $0 }.joined(separator: "\n")
                let spoken = rows.contains("") ? rows.map {
                    $0.isEmpty ? String(localized: "Blank line") : $0
                }.joined(separator: "\n") : content
                Text(verbatim: content)
                    .accessibilityLabel(Text(verbatim: spoken))
                    .textSelection(.enabled)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
