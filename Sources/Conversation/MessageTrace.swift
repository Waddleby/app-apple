import SwiftUI

struct MessageMenu<Actions: View>: ViewModifier {
    let text: String
    /// What the bubble draws, if that isn't the whole text at once.
    let drawn: [String]
    /// How many updates from connected apps it has.
    let updates: Int
    let details: () -> Void
    let debugEnabled: Bool
    let debug: () -> Void
    @ViewBuilder let actions: () -> Actions

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .contextMenu {
                CopyButton(text: text)
                if updates > 0 {
                    Button(updates == 1 ? "About This Update…" : "About These Updates…", systemImage: "bell") { details() }
                }
                LinkedPages(texts: [text] + drawn)
                if debugEnabled {
                    Button("Debug", systemImage: "ladybug") { debug() }
                }
                #if os(iOS)
                Divider()
                actions()
                #endif
            }
            #if os(macOS)
            .accessibilityActions { actions() }
            #endif
    }
}

struct CopyButton: View {
    let text: String

    var body: some View {
        Button("Copy", systemImage: "doc.on.doc") {
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            #else
            UIPasteboard.general.string = text
            #endif
        }
    }
}

/// For a text with links outside the messages. It can't be selected then, because that takes the long press.
struct LinkMenu: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        if text.linkedPages.isEmpty { content } else {
            content.contextMenu {
                CopyButton(text: text)
                LinkedPages(texts: [text])
            }
        }
    }
}

extension AttributedString {
    /// A link in a sentence is seen without its color too.
    var underlinedLinks: AttributedString {
        var text = self
        for run in runs where run.link != nil { text[run.range].underlineStyle = Text.LineStyle.single }
        return text
    }
}

/// The real addresses behind the links of these texts, each once, for the menu. A link can have any name. A part of a message can have
/// a link that the whole doesn't, so it needs each text as it is drawn.
struct LinkedPages: View {
    let texts: [String]
    @Environment(\.openURL) private var openURL

    var body: some View {
        let pages = texts.flatMap(\.linkedPages).reduce(into: [URL]()) { if !$0.contains($1) { $0.append($1) } }
        ForEach(pages, id: \.self) { page in
            Button { openURL(page) } label: { Label { Text(verbatim: page.absoluteString) } icon: { Image(systemName: "link") } }
        }
    }
}

struct MessageTraceSheet: View {
    let chat: ServerChat
    let message: ServerMessage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var trace: MessageTrace?
    @State private var failed = false
    @State private var refresh = 0

    private var content: some View {
        Group {
            if let trace, !trace.attempts.isEmpty {
                TraceOverview(trace: trace)
            } else if failed {
                ContentUnavailableView("Couldn’t load trace", systemImage: "wifi.exclamationmark",
                                       description: Text("Check the server connection and refresh."))
            } else if trace != nil {
                ContentUnavailableView("No model activity", systemImage: "waveform.path",
                                       description: Text("No model attempts are linked to this message yet."))
            } else {
                ProgressView("Loading trace…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var refreshButton: some View {
        Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }
            .labelStyle(.iconOnly)
            .help("Refresh trace")
            .keyboardShortcut("r")
    }

    private var doneButton: some View {
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
    }

    @ViewBuilder private var page: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 12) {
                        Text("Message Trace").font(.headline).accessibilityAddTraits(.isHeader)
                        if let trace, !trace.attempts.isEmpty {
                            RunStatus(trace: trace).font(.callout)
                        }
                    }
                    if let trace, !trace.attempts.isEmpty {
                        RunSummary(trace: trace)
                    }
                }
                Spacer(minLength: 0)
                refreshButton.buttonStyle(.borderless).frame(minWidth: 24, minHeight: 24)
                doneButton
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            content
        }
        .onExitCommand { dismiss() }
        .frame(minWidth: 600, idealWidth: 760, minHeight: 460, idealHeight: 600)
        #else
        NavigationStack {
            content
                .navigationTitle("Message Trace")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { refreshButton }
                    if let trace, !trace.attempts.isEmpty, typeSize <= .xLarge {
                        ToolbarItem(placement: .principal) {
                            VStack(spacing: 1) {
                                Text("Message Trace").font(.headline).accessibilityAddTraits(.isHeader)
                                RunStatus(trace: trace).font(.caption)
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) { doneButton }
                }
        }
        .withinDisplayRegion()
        #endif
    }

    var body: some View {
        page
            .task(id: refresh) {
                failed = false
                do {
                    repeat {
                        let result = try await chat.api.trace(message)
                        try Task.checkCancellation()
                        trace = result
                        guard result.attempts.contains(where: { $0.outcome == "pending" }) else { return }
                        try await Task.sleep(for: .seconds(2))
                    } while !Task.isCancelled
                } catch {
                    if !Task.isCancelled { trace = nil; failed = true }
                }
            }
    }
}

private typealias TraceFields = [String: String]

private struct TraceRow: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let offset: Int?
    let duration: Int?
    let input, output: TraceFields
    var attempt: Int?
    var tool = false
    var timing = false
    var failed = false

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query)
            || [input, output].contains { fields in
                fields.contains { $0.key.localizedStandardContains(query) || $0.value.localizedStandardContains(query) }
            }
    }
}

private func traceDuration(_ ms: Int) -> String {
    if ms < 1000 { return "\(ms) ms" }
    if ms < 60_000 { return (Double(ms) / 1000).formatted(.number.precision(.fractionLength(2))) + " s" }
    return "\(ms / 60_000)m \(ms / 1000 % 60)s"
}

struct TraceOverview: View {
    let trace: MessageTrace
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var search = ""
    @State private var filter = Filter.overview
    @State private var expanded = Set<String>()

    private enum Filter: String, CaseIterable {
        case overview = "Overview", all = "All steps", tools = "Tools", failures = "Failures"
        func includes(_ row: TraceRow) -> Bool {
            switch self {
            case .overview: !row.timing || row.failed
            case .all: true
            case .tools: row.tool
            case .failures: row.failed
            }
        }
    }

    private var rows: [TraceRow] {
        var result = [TraceRow]()
        for (i, run) in trace.attempts.enumerated() {
            let m = run.metrics
            var input: TraceFields = ["Type": run.kind]
            input["Started"] = run.startedAt.formatted(date: .abbreviated, time: .standard)
            if let files = run.profiles, !files.isEmpty { input["Profiles"] = files.joined(separator: "\n") }
            input["Model"] = m.model
            input["Work"] = m.role.map(workName)
            input["Reasoning effort"] = m.effort
            input["Speed"] = m.tier
            input["Input tokens"] = m.input?.formatted()
            input["Cached tokens"] = m.cached?.formatted()
            input["Context bytes"] = m.contextBytes?.formatted()
            input["Instruction bytes"] = m.instructionBytes?.formatted()
            input["Tool definition bytes"] = m.toolBytes?.formatted()
            var output: TraceFields = ["Result": run.outcome]
            if !run.disposition.isEmpty { output["Disposition"] = run.disposition }
            if run.recovered { output["Recovered"] = "Yes" }
            if let actions = run.actions, !actions.isEmpty { output["Actions"] = actions.joined(separator: ", ") }
            output["Output tokens"] = m.output?.formatted()
            output["Retries"] = m.providerRetries?.formatted()
            output["Setup"] = m.setupMs.map(traceDuration)
            output["First event"] = m.firstEventMs.map(traceDuration)
            output["First preview"] = m.firstPreviewMs.map(traceDuration)
            output["Searches"] = m.searches?.formatted()
            output["Reads"] = m.reads?.formatted()
            output["Stopped at"] = m.stoppedAt
            let title = trace.attempts.count == 1 ? "Run details" : "Attempt \(i + 1) · \(m.model ?? run.kind)"
            result.append(TraceRow(id: "run-\(i)", title: title, symbol: "cpu", offset: run.offsetMs,
                                   duration: run.durationMs, input: input, output: output, attempt: i,
                                   failed: !["pending", "returned"].contains(run.outcome)))
            var round = 0
            for (index, step) in run.steps.enumerated() {
                let tool = step.kind == "tool" || step.kind == "web"
                if step.kind == "model" { round += 1 }
                let label = step.name.replacing("_", with: " ").capitalized
                let operation = step.input?["tool"]
                let title = step.kind == "model" ? "Model round \(round)" : operation.map { label + " · " + $0 } ?? label
                let icon = step.kind == "web" ? "globe" : tool ? "wrench" : step.kind == "model" ? "waveform" : "clock"
                var input = step.input ?? [:]
                if tool { input["Operation"] = step.name }
                result.append(TraceRow(id: "\(i)-\(index)", title: title, symbol: icon,
                                       offset: run.offsetMs + step.startMs, duration: step.durationMs,
                                       input: input, output: step.output ?? [:], tool: tool,
                                       timing: step.kind == "phase", failed: step.failed == true))
            }
        }
        return result.sorted { ($0.offset ?? 0) < ($1.offset ?? 0) }
    }

    var body: some View {
        let events = rows
        let visible = events.filter { (filter.includes($0) || (filter == .overview && !search.isEmpty)) && $0.matches(search) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                #if os(iOS)
                VStack(alignment: .leading, spacing: 4) {
                    if typeSize > .xLarge { RunStatus(trace: trace) }
                    RunSummary(trace: trace)
                }
                #endif
                if trace.input != nil || trace.output != nil {
                    disclosure(TraceRow(id: "messages", title: "Conversation", symbol: "bubble.left.and.bubble.right",
                                        offset: nil, duration: nil, input: trace.input.map { ["": $0] } ?? [:], output: trace.output.map { ["": $0] } ?? [:]))
                        .padding(.horizontal, 12).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                }
                HStack(spacing: 10) {
                    SearchField("Search steps, inputs and outputs", text: $search)
                    Menu {
                        Picker("Show", selection: $filter) {
                            ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
                        }
                    } label: {
                        Label(filter.rawValue, systemImage: "line.3.horizontal.decrease.circle")
                    }.fixedSize()
                }
                if visible.isEmpty {
                    ContentUnavailableView("No matching steps", systemImage: "magnifyingglass")
                } else {
                    VStack(spacing: 0) {
                        ForEach(visible) { row in
                            if row.id != visible.first?.id { Divider() }
                            disclosure(row)
                        }
                    }
                }
                Text("\(visible.count) of \(events.count) steps. Costs are estimates from API prices. Your ChatGPT plan isn’t billed this way. Sensitive values are hidden.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    private func disclosure(_ row: TraceRow) -> some View {
        let open = expanded.contains(row.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if open { expanded.remove(row.id) } else { expanded.insert(row.id) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 10)
                    Image(systemName: row.failed ? "exclamationmark.circle" : row.symbol)
                        .foregroundStyle(row.failed ? Color.red : row.tool ? Color.accentColor : Color.secondary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: row.title).fontWeight(.medium).multilineTextAlignment(.leading)
                        if let tokens = row.output["round tokens"] {
                            Text(verbatim: [tokens + " tokens", row.output["estimated API cost"]].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let offset = row.offset {
                        Text("+\((Double(offset) / 1000).formatted(.number.precision(.fractionLength(2)))) s").foregroundStyle(.secondary)
                            .font(.caption.monospacedDigit())
                    }
                    if row.offset != nil {
                        Text(row.duration.map(traceDuration) ?? "—")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(row.duration == nil ? Color.secondary : Color.primary)
                            .frame(minWidth: 56, alignment: .trailing)
                    }
                }
                .padding(.vertical, 9)
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    if let index = row.attempt { timeline(trace.attempts[index]) }
                    fields("Input", row.input)
                    Divider()
                    fields("Output", row.output)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                .padding(.bottom, 10)
            }
        }
    }

    private func fields(_ title: String, _ values: TraceFields) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if values.isEmpty {
                Text("No details recorded").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(values.keys.sorted(), id: \.self) { key in
                let value = Text(verbatim: values[key] ?? "").textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if key.isEmpty {
                    value
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(key.prefix(1).uppercased() + key.dropFirst()).foregroundStyle(.secondary)
                            .frame(width: 100, alignment: .leading)
                        value.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.callout)
                }
            }
        }
    }

    @ViewBuilder private func timeline(_ run: MessageTrace.Attempt) -> some View {
        let tools = run.steps.filter { $0.kind == "tool" || $0.kind == "web" }
        if let duration = run.durationMs, duration > 0, !tools.isEmpty {
            VStack(spacing: 5) {
                HStack {
                    Text("Tool activity")
                    Spacer()
                    Text(traceDuration(duration)).monospacedDigit()
                }
                GeometryReader { proxy in
                    let scale = proxy.size.width / CGFloat(duration)
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        ForEach(tools.indices, id: \.self) { i in
                            let step = tools[i]
                            Capsule().fill(step.failed == true ? Color.red : Color.accentColor)
                                .frame(width: max(3, CGFloat(step.durationMs ?? 0) * scale))
                                .offset(x: min(proxy.size.width - 3, CGFloat(step.startMs) * scale))
                        }
                    }.clipped()
                }
                .frame(height: 7).accessibilityHidden(true)
            }
            .font(.caption).foregroundStyle(.secondary)
            Divider()
        }
    }
}

private struct RunStatus: View {
    let trace: MessageTrace

    var body: some View {
        if let last = trace.attempts.last {
            let complete = last.outcome == "returned" && last.disposition == "committed"
            let running = last.outcome == "pending"
            let state = last.outcome == "returned" && !last.disposition.isEmpty ? last.disposition : last.outcome
            HStack(spacing: 6) {
                Image(systemName: complete ? "checkmark.circle.fill" : running ? "clock" : "exclamationmark.triangle")
                    .foregroundStyle(complete ? Color.green : running ? Color.secondary : Color.orange)
                    .accessibilityHidden(true)
                Text(complete ? "Completed" : running ? "Running" : state.capitalized)
                if trace.attempts.allSatisfy({ $0.durationMs != nil }),
                   let elapsed = trace.attempts.map({ $0.offsetMs + ($0.durationMs ?? 0) }).max() {
                    Text(traceDuration(elapsed)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct RunSummary: View {
    let trace: MessageTrace

    /// The sum of what has a price. A web lookup has its cost on the tool step.
    private var cost: (usd: Double, partial: Bool)? {
        var usd = 0.0, priced = false, partial = false
        for attempt in trace.attempts {
            let m = attempt.metrics
            let rounds = attempt.steps.filter { $0.kind == "model" }
            if !rounds.isEmpty, rounds.count == m.modelRounds {
                let labels = attempt.steps.compactMap { $0.output?["estimated API cost"] }
                let costs = labels.compactMap { Double($0.replacing("≈ US$", with: "")) }
                usd += costs.reduce(0, +)
                priced = priced || !costs.isEmpty
                partial = partial || costs.count < labels.count || rounds.contains { $0.output?["estimated API cost"] == nil }
            } else if let model = m.model, let rate = ModelRate.published(model, tier: m.tier ?? "default"), let input = m.input, let output = m.output {
                let cached = min(input, m.cached ?? 0)
                usd += (Double(input - cached) * rate.input + Double(cached) * rate.cached + Double(output) * rate.output) / 1_000_000
                priced = true
            } else if attempt.outcome != "busy" {
                partial = true
            }
        }
        return priced ? (usd, partial) : nil
    }

    var body: some View {
        let counts = trace.attempts.compactMap { $0.metrics.tokens }
        let rounds = trace.attempts.compactMap { $0.metrics.modelRounds }.reduce(0, +)
        let tools = trace.attempts.reduce(0) { count, run in
            count + run.steps.count { $0.kind == "tool" || $0.kind == "web" }
        }
        let parts = [rounds > 0 ? (rounds == 1 ? "1 round" : "\(rounds) rounds") : nil,
                     tools == 1 ? "1 tool call" : "\(tools) tool calls",
                     counts.isEmpty ? nil : "\(counts.reduce(0, +).formatted()) tokens",
                     cost.map { String(format: $0.partial ? "≈ US$%.4f (partial)" : "≈ US$%.4f", $0.usd) }]
        let quantities = parts.compactMap { $0?.replacing(" ", with: "\u{00a0}") }
        let metrics = Text(quantities.joined(separator: "   "))
            .monospacedDigit()
            .help("Estimated from API prices. Your ChatGPT plan isn’t billed this way.")
            .accessibilityHint(cost == nil ? "" : "Estimated from API prices")
        let model = Text(verbatim: trace.attempts.last?.metrics.model ?? "").fontWeight(.medium)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                if trace.attempts.last?.metrics.model != nil { model }
                metrics
            }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 3) {
                if trace.attempts.last?.metrics.model != nil { model.lineLimit(1).truncationMode(.middle) }
                metrics.fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
}
