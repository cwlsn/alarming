import SwiftUI
import UIKit

extension View {
    /// Swipe down to close a sheet, but only after a deliberate pull. iOS closes a sheet on a short
    /// flick, which happens by accident when scrolling a sheet that opens at the top.
    func pullToDismiss(distance: CGFloat = 50, dismiss: @escaping () -> Void) -> some View {
        modifier(PullToDismiss(distance: distance, dismiss: dismiss))
    }
}

private struct PullToDismiss: ViewModifier {
    let distance: CGFloat
    let dismiss: () -> Void
    @State private var isPastThreshold = false

    func body(content: Content) -> some View {
        content
            // iOS still lets the sheet stretch, so a pull is felt and seen, then springs back unless it went far enough.
            .interactiveDismissDisabled()
            .gesture(SheetPull(distance: distance, isPastThreshold: $isPastThreshold, release: dismiss))
            .sensoryFeedback(.impact(weight: .light), trigger: isPastThreshold) { _, past in past }
    }
}

/// Watches how far the sheet itself moves under the finger, beside iOS's own drag rather than instead of it.
/// Measuring the sheet, not the finger, ignores drags that scroll the content or turn the time wheel.
private struct SheetPull: UIGestureRecognizerRepresentable {
    let distance: CGFloat
    @Binding var isPastThreshold: Bool
    let release: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard let view = recognizer.view, let window = view.window else { return }
        let top = view.convert(CGPoint.zero, to: window).y
        switch recognizer.state {
        case .began:
            context.coordinator.restingTop = top
        case .changed:
            isPastThreshold = top - context.coordinator.restingTop >= distance
        case .ended:
            if isPastThreshold { release() }
            isPastThreshold = false
        default:
            isPastThreshold = false
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var restingTop: CGFloat = 0

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
