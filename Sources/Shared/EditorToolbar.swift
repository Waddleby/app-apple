import SwiftUI

/// Cancel and Save of a form in a sheet.
struct EditorToolbar: ToolbarContent {
    var title: LocalizedStringKey = "Save"
    var saving = false
    let canSave: Bool
    let dismiss: DismissAction
    let save: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
            if saving {
                ProgressView().controlSize(.small).accessibilityLabel("Updating")
            } else {
                Button(title, action: save).disabled(!canSave)
            }
        }
    }
}

/// What is wrong with a form, below the field it is about.
struct FormIssue: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}
