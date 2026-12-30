import SwiftUI

/// What the reported tokens would cost, with the owner's own rates or the published ones.
struct TokenCost: View {
    let report: UsageReport
    let account: UUID
    @State private var editing = false
    @State private var rates: [String: ModelRate] = [:]

    private var key: String { "waddleby.modelRates." + account.uuidString }
    private var editable: [UsageReport.Row] { report.models.filter { $0.name != "unknown" && $0.detailed > 0 } }

    private func rate(_ agent: UsageReport.Agent) -> ModelRate? {
        rates[agent.model] ?? ModelRate.published(agent.model, tier: agent.tier, promotional: agent.promotional)
    }

    var body: some View {
        let total = report.total
        Section {
            estimate
            if total.detailed > 0 {
                LabeledContent("Uncached input", value: total.uncached, format: .number)
                LabeledContent("Cached input", value: total.cached, format: .number)
                LabeledContent("Output", value: total.output, format: .number)
            }
            if editable.isEmpty {
                Text(total.detailed > 0 ? "A model name is needed to customize rates." : "Waiting for a model to report its input and output tokens.")
                    .foregroundStyle(.secondary)
            } else {
                Button("Customize model rates…", systemImage: "slider.horizontal.3") { editing = true }
            }
        } header: { Text("Tokens & estimates") } footer: {
            Text("Breakdown available for \(total.detailed) of \(total.calls) calls. OpenAI text prices from Dec 29, 2026, with the Ultrafast promotion until Feb 28, 2027. Excludes cache writes, tools and other fees. Your ChatGPT plan isn’t billed this way.")
        }
        .onAppear {
            if let data = UserDefaults.standard.data(forKey: key),
               let saved = try? JSONDecoder().decode([String: ModelRate].self, from: data) { rates = saved }
        }
        .sheet(isPresented: $editing) {
            RateEditor(models: editable.map(\.name), rates: rates) { next in
                if let data = try? JSONEncoder().encode(next) {
                    UserDefaults.standard.set(data, forKey: key)
                    rates = next
                }
            }
        }
        if !report.agents.isEmpty {
            Section("Work & models") {
                ForEach(report.agents.enumerated(), id: \.offset) { AgentCost(agent: $0.element, rate: rate($0.element)) }
            }
        }
    }

    @ViewBuilder private var estimate: some View {
        let priced = report.agents.compactMap { agent in rate(agent).map { (price: $0.price(agent.totals), calls: agent.totals.detailed) } }
        let calls = priced.map(\.calls).reduce(0, +)
        if calls > 0 {
            LabeledContent(calls < report.total.calls ? "Partial usage cost" : "Estimated usage cost",
                           value: priced.map(\.price.cost).reduce(0, +), format: .dollars)
                .font(.headline)
            LabeledContent("Estimated cache savings", value: priced.map(\.price.savings).reduce(0, +), format: .dollars)
            Text("Priced \(calls) of \(report.total.calls) calls.")
                .font(.footnote).foregroundStyle(.secondary)
        } else if report.total.detailed > 0 {
            LabeledContent("Estimated usage cost", value: "Unavailable")
        }
    }
}

private struct AgentCost: View {
    let agent: UsageReport.Agent
    let rate: ModelRate?

    var body: some View {
        let row = agent.totals
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                if let rate, row.detailed > 0 {
                    Text(rate.price(row).cost, format: .dollars)
                } else {
                    Text("Unpriced").foregroundStyle(.secondary)
                }
            } label: {
                Text(usageName(row.name)).fontWeight(.semibold)
            }
            Text(verbatim: agent.model).textSelection(.enabled)
            Group {
                Text("\(agent.tier == "default" ? "Standard" : agent.tier.capitalized) · \(agent.effort) effort · \(row.calls) calls")
                if let rate {
                    Text("Input $\(rate.input.formatted()) · Cached $\(rate.cached.formatted()) · Output $\(rate.output.formatted()) per 1M")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
    }
}

private extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Currency {
    static var dollars: Self { .currency(code: "USD").precision(.fractionLength(2...5)) }
}

struct ModelRate: Codable, Equatable {
    let input, cached, output: Double

    // OpenAI API short-context text rates, USD per million tokens, 2026-12-29.
    // https://developers.openai.com/api/docs/pricing
    // The backend and the web client have the same table.
    static func published(_ model: String, tier: String = "default", promotional: Bool = false) -> ModelRate? {
        let base: ModelRate
        switch model {
        case "gpt-6.3-astra", "gpt-6.2-astra": base = .init(input: 8, cached: 0.4, output: 40)
        case "gpt-6.2-sol": base = .init(input: 2, cached: 0.1, output: 10)
        case "gpt-6.1-terra": base = .init(input: 1, cached: 0.05, output: 5)
        case "gpt-6-luna": base = .init(input: 0.1, cached: 0.01, output: 0.5)
        default: return nil
        }
        let factor: Double
        switch tier {
        case "standard", "default": factor = 1
        case "fast", "priority": factor = 2
        case "ultrafast" where ["gpt-6.2-astra", "gpt-6.2-sol"].contains(model): factor = promotional ? 3 : 6
        default: return nil
        }
        return ModelRate(input: base.input * factor, cached: base.cached * factor, output: base.output * factor)
    }

    func price(_ row: UsageReport.Row) -> (cost: Double, savings: Double) {
        let cost = Double(row.uncached) * input + Double(row.cached) * cached + Double(row.output) * output
        return (cost / 1_000_000, Double(row.cached) * (input - cached) / 1_000_000)
    }
}
