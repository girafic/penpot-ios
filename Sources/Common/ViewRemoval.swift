import SwiftUI

extension View {
    /// Runs `action` when the view is gone for good: its screen was closed, also from under
    /// others on top of it. `onDisappear` and the end of a `.task` come as soon as another
    /// screen is pushed over it.
    func onRemoval(_ action: @escaping @MainActor () -> Void) -> some View {
        background(RemovalProbe(action: action).allowsHitTesting(false).accessibilityHidden(true))
    }
}

/// An empty UIKit view: SwiftUI takes it apart with the view it belongs to.
private struct RemovalProbe: UIViewRepresentable {
    let action: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.action = action }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) { coordinator.action() }

    @MainActor
    final class Coordinator {
        var action: @MainActor () -> Void

        init(action: @escaping @MainActor () -> Void) { self.action = action }
    }
}
