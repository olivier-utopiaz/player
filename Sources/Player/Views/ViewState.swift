import SwiftUI
import Combine

/// Remplace @State : sur le SDK de macOS 27, @State est devenu une macro dont le module
/// n'est livré qu'avec Xcode. Cette version repose sur @StateObject et compile avec les
/// seuls outils en ligne de commande, sur macOS 14 comme sur les versions suivantes.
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
