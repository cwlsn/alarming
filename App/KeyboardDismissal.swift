import SwiftUI
import UIKit

extension View {
    /// Puts the keyboard away when the person taps anywhere outside a text input, on any screen or sheet in the window.
    func dismissesKeyboardOnTapOutside() -> some View {
        background(WindowTapInstaller().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// Adds one tap recognizer to the window itself, so it sees taps everywhere without taking them from the views they land on.
private struct WindowTapInstaller: UIViewRepresentable {
    func makeCoordinator() -> TapOutside { TapOutside() }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.coordinator = context.coordinator
        return probe
    }

    func updateUIView(_ uiView: Probe, context: Context) {}

    final class Probe: UIView {
        weak var coordinator: TapOutside?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window, let coordinator { coordinator.install(in: window) }
        }
    }
}

private final class TapOutside: NSObject, UIGestureRecognizerDelegate {
    private let recognizer = UITapGestureRecognizer()

    override init() {
        super.init()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        recognizer.addTarget(self, action: #selector(tapped))
    }

    func install(in window: UIWindow) {
        guard recognizer.view !== window else { return }
        recognizer.view?.removeGestureRecognizer(recognizer)
        window.addGestureRecognizer(recognizer)
    }

    @objc private func tapped() {
        recognizer.view?.endEditing(true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // A tap into a text input moves the focus there instead.
        var view = touch.view
        while let current = view {
            if current is UITextField || current is UITextView { return false }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
