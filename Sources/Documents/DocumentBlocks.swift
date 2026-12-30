import Foundation

/// Recognize tables at line boundaries, even directly below a heading.
/// Leave the original Markdown intact for inline formatting and export.
enum DocumentBlock {
    case lines([String])
    case table(columns: [Column], rows: [[String]])
    case code(String)

    enum Column { case leading, center, trailing }

    static func parse(_ source: String) -> [Self] {
        let lines = source.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [Self] = []
        var paragraph: [String] = []
        func flush() {
            if !paragraph.isEmpty {
                blocks.append(.lines(paragraph))
                paragraph = []
            }
        }

        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
                index += 1
                continue
            }
            if let fence = fence(line) {
                flush()
                let end = lines[(index + 1)...].firstIndex { next in
                    let next = next.trimmingCharacters(in: .whitespaces)
                    return next.hasPrefix(fence) && next.allSatisfy { $0 == fence.first }
                } ?? lines.count
                blocks.append(.code(lines[(index + 1)..<end].joined(separator: "\n")))
                index = end + 1
                continue
            }
            guard index + 1 < lines.count, let columns = columns(line, below: lines[index + 1]) else {
                paragraph.append(line)
                index += 1
                continue
            }
            flush()
            var rows = [fit(cells(line), columns.count)]
            index += 2
            while index < lines.count, isRow(lines[index]) {
                rows.append(fit(cells(lines[index]), columns.count))
                index += 1
            }
            blocks.append(.table(columns: columns, rows: rows))
        }
        flush()
        return blocks
    }

    private static func fence(_ line: String) -> String? {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard let mark = line.first, mark == "`" || mark == "~" else { return nil }
        let fence = line.prefix { $0 == mark }
        return fence.count >= 3 && (mark == "~" || !line.dropFirst(fence.count).contains("`")) ? String(fence) : nil
    }

    private static func isPiped(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("|") }

    private static func isRow(_ line: String) -> Bool {
        if isPiped(line) { return true }
        let start = line.trimmingCharacters(in: .whitespaces)
        let ends = ["- ", "* "].contains(where: start.hasPrefix) || start.hasPrefix("#") && start.drop { $0 == "#" }.hasPrefix(" ")
        return cells(line).count > 1 && !ends && fence(line) == nil
    }

    /// The columns of a table, if its head and the line below it start one. With pipes around it, a line is meant
    /// as a table even if the model counted wrong.
    private static func columns(_ head: String, below: String) -> [Column]? {
        guard head.contains("|"), below.contains("|"), var columns = alignment(below) else { return nil }
        let count = cells(head).count
        if count != columns.count {
            guard isPiped(head), isPiped(below) else { return nil }
            while columns.count < count { columns.append(.leading) }
        }
        return columns
    }

    /// Fill up a short row. Words after the last column stay readable in it.
    private static func fit(_ row: [String], _ count: Int) -> [String] {
        if row.count <= count { return row + Array(repeating: "", count: count - row.count) }
        return row.prefix(count - 1) + [row[(count - 1)...].filter { !$0.isEmpty }.joined(separator: " | ")]
    }

    private static func cells(_ line: String) -> [String] {
        var cells: [String] = []
        var value = ""
        var escaped = false
        for c in line.trimmingCharacters(in: .whitespaces) {
            if c == "|" && !escaped {
                cells.append(value.trimmingCharacters(in: .whitespaces))
                value = ""
            } else {
                if c == "|" && escaped { value.removeLast() }
                value.append(c)
            }
            escaped = c == "\\" && !escaped
        }
        if !value.isEmpty { cells.append(value.trimmingCharacters(in: .whitespaces)) }
        if cells.first == "" { cells.removeFirst() }
        return cells
    }

    private static func alignment(_ line: String) -> [Column]? {
        var columns: [Column] = []
        for cell in cells(line) {
            var rule = cell[...]
            let start = rule.first == ":"
            if start { rule.removeFirst() }
            let end = rule.last == ":"
            if end { rule.removeLast() }
            guard !rule.isEmpty, rule.allSatisfy({ $0 == "-" }) else { return nil }
            columns.append(end ? (start ? .center : .trailing) : .leading)
        }
        return columns.isEmpty ? nil : columns
    }
}

extension String {
    /// Where its links lead, each once. It reads the same pieces as `DocumentBody`, so no link on screen is missing. A short version shows
    /// the text as one piece.
    var linkedPages: [URL] {
        guard contains("://") else { return [] }
        let pieces = DocumentBlock.parse(self).flatMap { block -> [String] in
            switch block {
            case .lines(let lines): lines
            case .table(_, let rows): rows.flatMap(\.self)
            case .code: []
            }
        }
        return (pieces + [self]).compactMap(\.inlineMarkdown).flatMap { $0.runs.compactMap(\.link) }
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
