import AlarmingCore
import SwiftUI

extension Color {
    /// Readable as small text in both appearances.
    static let accentText = Color(uiColor: .accentText)
    static let canvas = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark ? UIColor(white: 0.04, alpha: 1) : UIColor(white: 0.99, alpha: 1)
    })
    /// Neutral fill for chips and fields.
    static let chip = Color.primary.opacity(0.06)
    /// The secondary highlight: a chosen chip or segment, washed in the accent, with its text in `accentText`.
    static let accentTint = Color(uiColor: .accentTint)
    static let hairline = Color.primary.opacity(0.10)
    /// Secondary text with at least 4.5:1 contrast on the canvas.
    static let quiet = Color(uiColor: UIColor {
        UIColor(white: $0.userInterfaceStyle == .dark ? 0.62 : 0.40, alpha: 1)
    })
    static let dusk = Color(red: 0.38, green: 0.31, blue: 0.75)
    private static let azure = Color(red: 0.05, green: 0.47, blue: 0.74)

    /// The primary highlight: morning blue through the accent into dusk. Every stop keeps white text at 4.5:1.
    static let accentGradient = LinearGradient(colors: [azure, accentFill, dusk],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Marks the next alarm to ring: pale gold into amber, deep enough at its end to hold on a light card.
    static let goldGradient = LinearGradient(colors: [Color(red: 1, green: 0.84, blue: 0.38), Color(red: 0.86, green: 0.55, blue: 0.10)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Night to morning blue. Dark enough throughout for white text.
    static func dawn(_ t: Double) -> Color {
        t < 0.5 ? dusk.mix(with: accentFill, by: t * 2) : accentFill.mix(with: azure, by: t * 2 - 1)
    }
}

extension UIColor {
    /// Also tints the chosen segment of every segmented control, through its appearance.
    static let accentTint = UIColor {
        UIColor(red: 0.15, green: 0.39, blue: 0.92, alpha: $0.userInterfaceStyle == .dark ? 0.38 : 0.18)
    }
    static let accentText = UIColor {
        $0.userInterfaceStyle == .dark ? UIColor(red: 0.45, green: 0.68, blue: 1, alpha: 1) : UIColor(red: 0.10, green: 0.33, blue: 0.82, alpha: 1)
    }
}

/// Slowly drifting sky, with stars at night.
struct LivingSky: View {
    let minute: Int
    /// More, larger and brighter stars, for a screen with little else on it.
    var starryNight = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sky = SkyPalette(minuteOfDay: minute)
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion || Services.isUITesting)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                let drift = reduceMotion ? 0 : Float(sin(time * 0.45)) * 0.16
                let sway = reduceMotion ? 0 : Float(cos(time * 0.33)) * 0.12
                // TimelineView would stack its children, so both layers live in one ZStack.
                ZStack {
                    MeshGradient(
                        width: 3, height: 3,
                        points: [
                            [0, 0], [0.5, 0], [1, 0],
                            [0, 0.5 - sway], [0.5 + drift, 0.5 + sway], [1, 0.5 + drift],
                            [0, 1], [0.5, 1], [1, 1],
                        ],
                        colors: [
                            Color(sky.top), Color(sky.top), Color(sky.top),
                            Color(sky.middle), Color(sky.middle), Color(sky.top),
                            Color(sky.middle), Color(sky.horizon), Color(sky.horizon),
                        ])
                    Stars(time: reduceMotion ? 0 : time, isBold: starryNight).opacity(sky.night)
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: minute)
        .accessibilityHidden(true)
    }
}

private struct Stars: View {
    let time: TimeInterval
    var isBold = false

    var body: some View {
        Canvas { context, size in
            for index in 0..<(isBold ? 90 : 36) {
                // The golden ratio scatters points evenly without looking like a grid.
                let x = (Double(index) * 0.618034).truncatingRemainder(dividingBy: 1) * size.width
                let y = (Double(index) * 0.414214 + 0.1).truncatingRemainder(dividingBy: 1) * size.height
                let radius = (0.6 + Double(index % 3) * 0.35) * (isBold ? 1.4 : 1)
                let pace = 0.7 + Double(index % 5) * 0.25
                let twinkle = isBold ? 0.6 + 0.35 * sin(time * pace + Double(index)) : 0.35 + 0.25 * sin(time * pace + Double(index))
                let star = CGRect(x: x, y: y, width: radius * 2, height: radius * 2)
                // A few bright ones get a soft halo.
                if isBold, index.isMultiple(of: 9) {
                    context.fill(Path(ellipseIn: star.insetBy(dx: -radius * 2.5, dy: -radius * 2.5)), with: .color(.white.opacity(twinkle * 0.15)))
                }
                context.fill(Path(ellipseIn: star), with: .color(.white.opacity(twinkle)))
            }
        }
    }
}

/// A soft sky fading down from the top of the screen. With nothing else on screen it reaches further, with more stars.
struct SkyBackdrop: View {
    let minute: Int
    var isFull = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if colorScheme == .dark {
                LivingSky(minute: minute, starryNight: isFull).opacity(isFull ? 0.85 : 0.6)
            } else {
                // Night colors look gray on white, so light mode keeps a soft morning.
                LinearGradient(colors: [.dusk.opacity(0.22), .accentFill.opacity(0.12), .cyan.opacity(0.16)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: isFull ? 0.35 : 0),
                                     .init(color: .clear, location: isFull ? 0.95 : 0.5)],
                             startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
    }
}

/// A pane of glass over the sky, shared by alarm cards and the editor's sections.
struct GlassPanel: ViewModifier {
    static let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    /// Chips inside keep a 10 point corner, so their curves follow the panel's.
    static let inset: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(Self.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Behind the content rather than around it: wrapped in glass, the Sound menu hides its choices from UI tests.
            .background { Color.clear.glassEffect(.regular, in: Self.shape) }
    }
}

extension View {
    func glassPanel() -> some View { modifier(GlassPanel()) }
}

/// Snoozes as bars sized by how long each lasts.
struct SnoozeLadder: View {
    /// nil when snoozing never ends.
    let intervals: [Int]?
    let height: CGFloat
    var style: AnyShapeStyle?

    var body: some View {
        GeometryReader { proxy in
            let values = intervals ?? Array(repeating: 1, count: 6)
            let spacing: CGFloat = values.count > 12 ? 1.5 : 4
            // A small base keeps the shortest snooze visible beside the longest.
            let base = Double(values.reduce(0, +)) * 0.012
            let total = values.reduce(0) { $0 + Double($1) + base }
            let room = max(0, proxy.size.width - spacing * CGFloat(max(0, values.count - 1)))
            HStack(spacing: spacing) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, seconds in
                    let width = total > 0 ? room * (Double(seconds) + base) / total : 0
                    bar(index: index, count: values.count, width: width)
                        .transition(.scale(scale: 0.2, anchor: .leading).combined(with: .opacity))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func bar(index: Int, count: Int, width: CGFloat) -> some View {
        let t = count > 1 ? Double(index) / Double(count - 1) : 0
        return RoundedRectangle(cornerRadius: min(height / 2, 7), style: .continuous)
            .fill(style ?? AnyShapeStyle(Color.dawn(t).gradient))
            .opacity(intervals == nil ? 1 - t * 0.85 : 1)
            .frame(width: width)
    }
}

/// An alarm clock with cat ears: the app icon, alive. The hands sweep into place.
struct ClockMark: View {
    var size: CGFloat = 160
    /// Drawn in the text color with the hands cut out, so whatever is behind shows through them.
    var knockout = false
    @State private var isSet = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fill = knockout ? Color.primary : Color.accentFill
        // Drawn at 160 points and scaled, so the strokes keep their proportions.
        ZStack {
            ear(-1, fill)
            ear(1, fill)
            Circle().fill(fill).frame(width: 110)
            Group {
                hand(34).rotationEffect(.degrees(isSet ? 360 : 0))
                hand(25).rotationEffect(.degrees(isSet ? 210 : 0))
            }
            .blendMode(knockout ? .destinationOut : .normal)
        }
        .compositingGroup()
        .frame(width: 160, height: 160)
        .scaleEffect(size / 160)
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(duration: 1.1, bounce: 0.2), value: isSet)
        .onAppear { isSet = true }
        .accessibilityHidden(true)
    }

    private func ear(_ side: CGFloat, _ fill: Color) -> some View {
        let shape = Path { path in
            func point(_ degrees: Double, _ radius: CGFloat) -> CGPoint {
                CGPoint(x: 80 + side * radius * cos(degrees * .pi / 180), y: 80 - radius * sin(degrees * .pi / 180))
            }
            path.addLines([point(32, 47), point(53, 73), point(74, 47)])
            path.closeSubpath()
        }
        return ZStack {
            shape.fill(fill)
            shape.stroke(fill, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
        }
    }

    private func hand(_ length: CGFloat) -> some View {
        Path { path in
            path.move(to: CGPoint(x: 80, y: 80))
            path.addLine(to: CGPoint(x: 80, y: 80 - length))
        }
        .stroke(.white, style: StrokeStyle(lineWidth: 11, lineCap: .round))
    }
}

/// Dips under the finger and springs back.
struct SpringyButtonStyle: ButtonStyle {
    var scale = 0.9

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(duration: 0.28, bounce: 0.5), value: configuration.isPressed)
    }
}
