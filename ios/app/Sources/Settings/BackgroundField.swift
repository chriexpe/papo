//! The disc on which background colours are picked: the angle is the hue, and further out is more
//! vivid. A finger moves the colour under it, or puts down another one.

import PapoFFI
import PapoModel
import SwiftUI

struct BackgroundField: View {
    private static let side: CGFloat = 240
    private static let handle: CGFloat = 30
    /// From the middle to where the most vivid colours are. A handle has room outside of it.
    private static let radius = (side - handle) / 2

    @Binding var disc: BackgroundDisc

    var body: some View {
        ZStack {
            DotField(radius: Self.radius)
            ForEach(Array(disc.background.colours.enumerated()), id: \.offset) { index, colour in
                handle(index, colour)
            }
            DiscTouches(radius: Self.radius) { place, isFirst in
                if isFirst { disc.press(at: place) } else { disc.move(to: place) }
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Background colour")
        .accessibilityIdentifier("background-field")
    }

    private func handle(_ index: Int, _ colour: FfiBackgroundColour) -> some View {
        let place = DiscPlace(of: colour)
        let vividness = colour.vividness.formatted(.percent.precision(.fractionLength(0)))
        return Circle()
            .fill(Color(backgroundSwatch(colour: colour)))
            .overlay {
                Circle().strokeBorder(.white, lineWidth: index == disc.selected ? 4 : 2)
            }
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .frame(width: Self.handle, height: Self.handle)
            .offset(x: place.x * Self.radius, y: place.y * Self.radius)
            .accessibilityElement()
            .accessibilityLabel("Colour \(index + 1)")
            .accessibilityValue(
                "Hue \(Int(colour.hueDegrees))°, \(vividness) vivid"
            )
            .accessibilityAddTraits(index == disc.selected ? .isSelected : [])
            // Up and down turn the hue, and the two actions change how vivid it is.
            .accessibilityAdjustableAction { direction in
                let turn: Float = direction == .increment ? 15 : 345
                disc.set(
                    FfiBackgroundColour(
                        hueDegrees: (colour.hueDegrees + turn).truncatingRemainder(
                            dividingBy: 360), vividness: colour.vividness), at: index)
            }
            .accessibilityAction(named: "More vivid") { change(index, colour, by: 0.1) }
            .accessibilityAction(named: "Less vivid") { change(index, colour, by: -0.1) }
    }

    private func change(_ index: Int, _ colour: FfiBackgroundColour, by vividness: Float) {
        disc.set(
            FfiBackgroundColour(
                hueDegrees: colour.hueDegrees,
                vividness: min(max(colour.vividness + vividness, 0), 1)), at: index)
    }
}

/// Every colour that there is, as dots.
private struct DotField: View {
    private static let step: CGFloat = 12
    private static let dot: CGFloat = 5

    let radius: CGFloat

    var body: some View {
        Canvas { context, size in
            let steps = Int(radius / Self.step)
            for row in -steps...steps {
                for column in -steps...steps {
                    let (x, y) = (CGFloat(column) * Self.step, CGFloat(row) * Self.step)
                    guard hypot(x, y) <= radius else { continue }
                    let place = DiscPlace(x: x / radius, y: y / radius)
                    let centre = CGPoint(x: size.width / 2 + x, y: size.height / 2 + y)
                    context.fill(
                        Path(
                            ellipseIn: CGRect(
                                x: centre.x - Self.dot / 2, y: centre.y - Self.dot / 2,
                                width: Self.dot, height: Self.dot)),
                        with: .color(Color(backgroundSwatch(colour: place.colour))))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Tells where a finger is from the moment it touches the disc. SwiftUI's own gestures would leave it
/// to the list around it, which scrolls.
private struct DiscTouches: UIViewRepresentable {
    let radius: CGFloat
    let touched: (_ place: DiscPlace, _ isFirst: Bool) -> Void

    func makeUIView(context: Context) -> Disc { Disc() }

    func updateUIView(_ disc: Disc, context: Context) {
        disc.radius = radius
        disc.touched = touched
    }

    final class Disc: UIView, UIGestureRecognizerDelegate {
        fileprivate var radius: CGFloat = 1
        fileprivate var touched: (DiscPlace, Bool) -> Void = { _, _ in }

        init() {
            super.init(frame: .zero)
            let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
            press.minimumPressDuration = 0
            press.delegate = self
            addGestureRecognizer(press)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not made from a nib") }

        /// Beside the disc the list scrolls as everywhere.
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            let place = place(of: point)
            return hypot(place.x, place.y) * radius <= min(bounds.width, bounds.height) / 2
        }

        /// No other swipe comes first: neither the list's nor the one that goes back.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer
        }

        @objc private func pressed(_ press: UILongPressGestureRecognizer) {
            switch press.state {
            case .began: touched(place(of: press.location(in: self)), true)
            case .changed: touched(place(of: press.location(in: self)), false)
            default: break
            }
        }

        private func place(of point: CGPoint) -> DiscPlace {
            DiscPlace(x: (point.x - bounds.midX) / radius, y: (point.y - bounds.midY) / radius)
        }
    }
}
