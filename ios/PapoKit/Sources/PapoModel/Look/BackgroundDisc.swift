//! The background colours as points on a disc, where the angle is the hue and the distance from the
//! middle how vivid it is, and what a finger or a button does to them. Drawing it is the screen's.

import Foundation
public import PapoFFI

/// From the middle of the disc, in shares of its radius. `y` grows downwards, as on the screen.
public struct DiscPlace: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public init(of colour: FfiBackgroundColour) {
        let angle = Double(colour.hueDegrees) * .pi / 180
        x = cos(angle) * Double(colour.vividness)
        y = -sin(angle) * Double(colour.vividness)
    }

    /// The colour there, or on the edge nearest to it.
    public var colour: FfiBackgroundColour {
        let degrees = atan2(-y, x) * 180 / .pi
        return FfiBackgroundColour(
            hueDegrees: Float(degrees < 0 ? degrees + 360 : degrees),
            vividness: Float(min(hypot(x, y), 1)))
    }

    func distance(to other: DiscPlace) -> Double { hypot(x - other.x, y - other.y) }
}

public struct BackgroundDisc: Equatable, Sendable {
    public static let mostColours = 3
    /// How near a finger has to come to a colour to take hold of it. Elsewhere it puts down a new one.
    private static let reach = 0.25

    public private(set) var background: FfiBackground
    /// The place in `background.colours` of the one that is moved and removed.
    public private(set) var selected = 0
    private var harmony: UInt32 = 0

    public init(_ background: FfiBackground) {
        self.background = background
    }

    public var strength: Float {
        get { background.strength }
        set { background.strength = newValue }
    }

    public var mayAdd: Bool { background.colours.count < Self.mostColours }
    public var mayRemove: Bool { !background.colours.isEmpty }

    /// A finger came down. Takes hold of the colour under it, adds one there while there is room, and
    /// otherwise brings the nearest one.
    public mutating func press(at place: DiscPlace) {
        let nearest = background.colours.enumerated()
            .map { (index: $0.offset, distance: DiscPlace(of: $0.element).distance(to: place)) }
            .min { $0.distance < $1.distance }
        if let nearest, nearest.distance <= Self.reach || !mayAdd {
            selected = nearest.index
            move(to: place)
        } else {
            append(place.colour)
        }
    }

    /// The finger that came down goes on.
    public mutating func move(to place: DiscPlace) { set(place.colour, at: selected) }

    public mutating func set(_ colour: FfiBackgroundColour, at index: Int) {
        guard background.colours.indices.contains(index) else { return }
        selected = index
        background.colours[index] = colour
    }

    /// Adds the opposite of the first colour, or Papo's own where there is none.
    public mutating func add() {
        guard mayAdd else { return }
        guard let first = background.colours.first else {
            append(defaultBackground().colours[0])
            return
        }
        append(
            FfiBackgroundColour(
                hueDegrees: (first.hueDegrees + 180).truncatingRemainder(dividingBy: 360),
                vividness: first.vividness))
    }

    public mutating func remove() {
        guard mayRemove else { return }
        background.colours.remove(at: selected)
        selected = max(0, min(selected, background.colours.count - 1))
    }

    /// Arranges other colours around the first one, each time in another way.
    public mutating func harmonise() {
        background = backgroundInHarmony(background: background, step: harmony)
        harmony += 1
        selected = 0
    }

    private mutating func append(_ colour: FfiBackgroundColour) {
        // Without any strength the first colour would do nothing.
        if background.colours.isEmpty, background.strength == 0 {
            background.strength = defaultBackground().strength
        }
        background.colours.append(colour)
        selected = background.colours.count - 1
    }
}
