import SwiftUI

extension View {
    /// Runs `action` when the view is gone for good: its screen was closed, also from under
    /// others on top of it. `onDisappear` and the end of a `.task` come as soon as another
    /// screen is pushed over it.
    func onRemoval(_ action: @escaping @MainActor () -> Void) -> some View {
        background(RemovalProbe(onRemoval: action).allowsHitTesting(false).accessibilityHidden(true))
    }

    /// Pull to refresh; use this, not SwiftUI's `refreshable`. iOS 26 never frees the refresh
    /// control of a closed screen (a layout constraint of the navigation bar holds it), and
    /// SwiftUI's holds its action: with it the screen's view, and so all its state. A file
    /// closed stayed in memory with its pages and search index. Here the control keeps an
    /// empty box.
    func penpotRefreshable(_ action: @escaping @MainActor () async -> Void) -> some View {
        modifier(ReleasingRefresh(action: action))
    }
}

private struct ReleasingRefresh: ViewModifier {
    let action: @MainActor () async -> Void
    @State private var box = Box()

    @MainActor
    final class Box {
        var action: (@MainActor () async -> Void)?
    }

    func body(content: Content) -> some View {
        content
            .refreshable { [box] in await box.action?() }
            .background(RemovalProbe(onUpdate: { [box, action] in box.action = action },
                                     onRemoval: { [box] in box.action = nil })
                .allowsHitTesting(false).accessibilityHidden(true))
    }
}

/// An empty UIKit view: SwiftUI takes it apart with the view it belongs to.
private struct RemovalProbe: UIViewRepresentable {
    var onUpdate: (@MainActor () -> Void)?
    let onRemoval: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onRemoval = onRemoval
        onUpdate?()
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.onRemoval?()
        coordinator.onRemoval = nil
    }

    @MainActor
    final class Coordinator {
        var onRemoval: (@MainActor () -> Void)?
    }
}
