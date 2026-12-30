import SwiftUI

/// A text field of a project form. It keeps its platform label on Mac and has it above the text on iPhone.
struct ProjectTextField: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let prompt: LocalizedStringKey
    var lines = 1...1

    init(_ label: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey = "Optional", lines: ClosedRange<Int> = 1...1) {
        self.label = label
        _text = text
        self.prompt = prompt
        self.lines = lines
    }

    var body: some View {
        let field = TextField(label, text: $text, prompt: Text(prompt), axis: lines.upperBound > 1 ? .vertical : .horizontal).lineLimit(lines)
        #if os(iOS)
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            field.labelsHidden()
        }
        #else
        field
        #endif
    }
}

struct CurrencyField: View {
    @Binding var text: String

    var body: some View {
        ProjectTextField("Currency", text: $text, prompt: "CHF")
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.characters)
            #endif
    }
}

struct QuantityStepper: View {
    @Binding var quantity: Int

    var body: some View {
        Stepper(value: $quantity, in: 1...10000) {
            AdaptivePair(stacked: 2) { Text("Quantity") } trailing: { Text(quantity, format: .number) }
                .monospacedDigit()
        }
        .accessibilityLabel("Quantity")
        .accessibilityValue(Text(quantity, format: .number))
    }
}

extension WorkTopic {
    /// The currency for a new amount.
    var currency: String { limits?.currency ?? Locale.current.currency?.identifier ?? "CHF" }
}
