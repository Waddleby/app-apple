import SwiftUI

typealias PolicySuite = DecisionLabReport.Evaluation

struct PolicyResults: View {
    let suite: PolicySuite
    @State private var failuresOnly = false

    var body: some View {
        WorkList {
            Section {
                if suite.cases.isEmpty {
                    Text("No scenarios available").foregroundStyle(.secondary)
                } else {
                    LabeledContent("Scenarios passed", value: "\(suite.passed) of \(suite.cases.count)")
                        .font(.headline).labeledContentStyle(.report).monospacedDigit()
                    if suite.passed < suite.cases.count {
                        Toggle("Show only failures", isOn: $failuresOnly)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } footer: {
                Text("Suite \(suite.version) runs the server’s rules on made-up data.")
            }
            let areas = Dictionary(grouping: suite.cases.filter { !failuresOnly || !$0.passed }, by: \.area)
            ForEach(areas.sorted { $0.key < $1.key }, id: \.key) { area, scenarios in
                Section(area) { ForEach(scenarios) { ScenarioResult(scenario: $0) } }
            }
        }
        .navigationTitle("Proactive Checks").inlineTitle()
    }
}

private struct ScenarioResult: View {
    let scenario: PolicySuite.Scenario

    var body: some View {
        let actual = label(scenario.actual), expected = label(scenario.expected)
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: scenario.input).fixedSize(horizontal: false, vertical: true)
            if scenario.passed {
                Label(actual, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent {
                        Text(verbatim: actual).fontWeight(.medium)
                    } label: {
                        Label {
                            Text("Actual")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                    }
                    LabeledContent("Expected", value: expected)
                }
                .font(.callout)
                .labeledContentStyle(.report)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: scenario.input))
        .accessibilityValue(scenario.passed ? "Passed. \(actual)" : "Failed. Actual, \(actual). Expected, \(expected).")
    }

    private func label(_ text: String) -> String {
        switch text {
        case "": "No result"
        case "quiet_hours": "Hold for morning"
        case "familiar": "Routine"
        case "learning": "Learn again"
        case "silent": "Stay quiet"
        default: text.prefix(1).uppercased() + text.dropFirst()
        }
    }
}
