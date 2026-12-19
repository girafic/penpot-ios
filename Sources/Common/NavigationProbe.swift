import SwiftUI

/// Reaches the navigation controller a view is in, to go back to its first screen.
///
/// A screen pushed by a view's own `NavigationLink { … }` isn't in the stack's `path`, so
/// emptying the path leaves it open; and the detail column of a `NavigationSplitView` keeps
/// its screens even when the `NavigationStack` in it gets another identity. Going back in
/// UIKit is what the back button's menu does, and SwiftUI follows it.
///
/// Put it in the background of the stack's first screen.
struct NavigationProbe: UIViewControllerRepresentable {
    @MainActor
    final class Target {
        fileprivate weak var controller: UIViewController?

        /// - Returns: whether a screen was open over the first one.
        @discardableResult
        func popToRoot() -> Bool {
            let popped = controller?.navigationController?.popToRootViewController(animated: false)
            return popped?.isEmpty == false
        }
    }

    let target: Target

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        target.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        target.controller = controller
    }
}
