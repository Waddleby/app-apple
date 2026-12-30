import SwiftUI

/// A number with its name. Nothing if there is nothing to count.
struct CountRow: View {
    let title: LocalizedStringKey
    let count: Int?

    init(_ title: LocalizedStringKey, _ count: Int?) {
        self.title = title
        self.count = count
    }

    var body: some View {
        if let count, count > 0 { LabeledContent(title, value: count, format: .number) }
    }
}
