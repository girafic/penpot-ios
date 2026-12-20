import SwiftUI
import UIKit

/// Pans with a mouse wheel or two fingers on a trackpad, which SwiftUI's `DragGesture`
/// never hears of; with ⌘ or ⌃ held it zooms, as Penpot's canvas does.
///
/// Put it in the background of what it scrolls. The recognizer sits on the screen's own
/// view, where it sees the scrolling over everything in it, and takes no touches.
struct ScrollPan: UIViewRepresentable {
    /// How far the wheel moved, in points.
    let onPan: (CGSize) -> Void
    /// The factor to zoom by, and where the pointer is, from the middle of the view.
    let onZoom: (CGFloat, CGSize) -> Void

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.onPan = onPan
        view.onZoom = onZoom
    }

    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.detach() }

    final class Probe: UIView, UIGestureRecognizerDelegate {
        var onPan: (CGSize) -> Void = { _ in }
        var onZoom: (CGFloat, CGSize) -> Void = { _, _ in }
        private var lastTranslation: CGPoint = .zero
        private lazy var recognizer: UIPanGestureRecognizer = {
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
            recognizer.allowedScrollTypesMask = .all
            recognizer.allowedTouchTypes = []
            recognizer.delegate = self
            return recognizer
        }()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard window != nil else { return }
            var responder: UIResponder? = next
            while let current = responder, !(current is UIViewController) { responder = current.next }
            (responder as? UIViewController)?.view.addGestureRecognizer(recognizer)
        }

        func detach() { recognizer.view?.removeGestureRecognizer(recognizer) }

        @objc private func scrolled(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .began { lastTranslation = .zero }
            let translation = recognizer.translation(in: self)
            let moved = CGPoint(x: translation.x - lastTranslation.x, y: translation.y - lastTranslation.y)
            lastTranslation = translation
            if recognizer.modifierFlags.contains(.command) || recognizer.modifierFlags.contains(.control) {
                let pointer = recognizer.location(in: self)
                onZoom(Self.zoomFactor(moved.y), CGSize(width: pointer.x - bounds.midX, height: pointer.y - bounds.midY))
            } else {
                onPan(CGSize(width: moved.x, height: moved.y))
            }
        }

        /// A wheel's notch is some 10 points: a step that can be followed.
        static func zoomFactor(_ distance: CGFloat) -> CGFloat { exp(distance / 200) }

        // Not in `shouldReceive`: the recognizer learns where the pointer is after that.
        override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            bounds.contains(recognizer.location(in: self))
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
