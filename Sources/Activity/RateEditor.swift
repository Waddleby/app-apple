import SwiftUI

struct RateEditor: View {
    let models: [String]
    let save: ([String: ModelRate]) -> Void
    @State private var values: [String: [String]]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    init(models: [String], rates: [String: ModelRate], save: @escaping ([String: ModelRate]) -> Void) {
        self.models = models + rates.keys
        self.save = save
        _values = State(initialValue: rates.mapValues { [$0.input, $0.cached, $0.output].map { String($0) } })
    }

    private var validation: (result: [String: ModelRate]?, issues: [String: String]) {
        var parsed: [String: ModelRate] = [:]
        var issues: [String: String] = [:]
        for (model, fields) in values {
            let clean = fields.map { $0.trimmingCharacters(in: .whitespaces).replacing(",", with: ".") }
            if clean.allSatisfy(\.isEmpty) { continue }
            let rates = clean.compactMap { Double($0) }
            guard rates.count == 3, rates.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1e9 }) else {
                issues[model] = clean.contains("")
                    ? "Enter all three rates or clear the override."
                    : "Enter numbers from 0 to 1 billion."
                continue
            }
            guard rates[1] <= rates[0] else {
                issues[model] = "Cached input can’t cost more than uncached input."
                continue
            }
            parsed[model] = ModelRate(input: rates[0], cached: rates[1], output: rates[2])
        }
        return (issues.isEmpty ? parsed : nil, issues)
    }

    private func field(_ title: String, model: String, index: Int, standard: Double?) -> some View {
        let reference = standard.map { "Standard $\($0.formatted())" }
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let reference {
                    Text(reference).font(.caption).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
            TextField(title, text: Binding(
                get: { values[model]?[index] ?? "" },
                set: { values[model, default: ["", "", ""]][index] = $0 }
            ), prompt: Text("USD"))
            .labelsHidden()
            .monospacedDigit()
            .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
            .accessibilityLabel("\(title) for \(model), USD per million tokens. \(reference ?? "")")
            #if os(iOS)
            .keyboardType(.decimalPad)
            .frame(minHeight: 44)
            #endif
        }
    }

    var body: some View {
        let check = validation
        let displayedModels = Set(models).union(values.keys).sorted()
        NavigationStack {
            Form {
                if displayedModels.isEmpty {
                    Text("No model rates to edit for this period.").foregroundStyle(.secondary)
                } else {
                    Text("In USD per million tokens, for all speeds and the whole period.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(displayedModels, id: \.self) { model in
                    let base = ModelRate.published(model)
                    Section {
                        field("Uncached input", model: model, index: 0, standard: base?.input)
                        field("Cached input", model: model, index: 1, standard: base?.cached)
                        field("Output", model: model, index: 2, standard: base?.output)
                        if let issue = check.issues[model] { FormIssue(issue) }
                        Button("Clear override") { values[model] = nil }
                            .disabled(values[model]?.contains(where: { !$0.isEmpty }) != true)
                            .accessibilityLabel("Clear override for \(model)")
                    } header: {
                        Text(verbatim: model).textCase(nil).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    } footer: {
                        Text(base == nil ? "Leave all three blank to skip this model." : "Leave all three fields blank to use automatic tier pricing.")
                    }
                }
            }
            .formStyle(.grouped).navigationTitle("Model rates")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .toolbar {
                EditorToolbar(canSave: check.result != nil, dismiss: dismiss) {
                    if let result = validation.result { save(result); dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, idealWidth: 450, minHeight: 300, idealHeight: 440)
        #endif
    }
}
