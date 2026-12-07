import SwiftUI
import Combine

/// Replaces @State: in the macOS 27 SDK, @State became a macro whose module
/// only ships with Xcode. This version relies on @StateObject and compiles with
/// the command line tools alone, on macOS 14 as well as later versions.
@MainActor @propertyWrapper
struct ViewState<Value>: DynamicProperty {
    final class Box: ObservableObject {
        @Published var value: Value
        init(_ value: Value) { self.value = value }
    }

    @StateObject private var box: Box

    init(wrappedValue: Value) {
        _box = StateObject(wrappedValue: Box(wrappedValue))
    }

    var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    var projectedValue: Binding<Value> { $box.value }
}
