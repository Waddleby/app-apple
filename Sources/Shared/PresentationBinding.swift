import SwiftUI

extension Binding {
    /// A presentation is active while it has a value. Dismissal clears the value.
    func isPresent<Item>() -> Binding<Bool> where Value == Item? {
        Binding<Bool>(
            get: { wrappedValue != nil },
            set: { if !$0 { wrappedValue = nil } }
        )
    }
}
