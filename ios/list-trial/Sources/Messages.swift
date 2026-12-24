//! Invented messages, each made from its number alone: a number gives the same message in every run
//! and on every machine. No random numbers, no clock, and no `Hasher`, which differs by launch.

import Foundation

struct Message {
    /// Its place in the history. The ones that are put in above the first have negative numbers.
    let number: Int
    let text: String
    let hasPicture: Bool
    /// A link's card, which came after the message itself.
    var hasCard = false

    init(number: Int) {
        var dice = Dice(seed: number)
        self.number = number
        hasPicture = dice.roll(12) == 0
        // Half are one line, and one in fifteen has more than ten.
        let lines =
            switch dice.roll(30) {
            case 0..<15: 1
            case 15..<23: 2 + dice.roll(3)
            case 23..<28: 5 + dice.roll(6)
            default: 11 + dice.roll(10)
            }
        let count = max(1, lines * 6 - dice.roll(5))
        let words = (0..<count).map { _ in Self.words[dice.roll(Self.words.count)] }
        text = words.joined(separator: " ").capitalizedFirst + "."
    }

    private static let words = [
        "the", "lemon", "tart", "goes", "in", "at", "seven", "and", "we", "need", "two", "more",
        "chairs", "from", "upstairs", "before", "rain", "starts", "again", "bring", "a", "blanket",
        "for", "garden", "nobody", "found", "small", "ladle", "yet", "so", "use", "big", "spoon",
        "music", "after", "dinner", "if", "neighbours", "agree", "maybe",
    ]
}

/// SplitMix64: a fixed row of numbers for each seed. The 19 was looked for: it makes messages 1,200
/// and 9,999 tall ones without a picture, which the scenarios count on.
private struct Dice {
    private var state: UInt64

    init(seed: Int) {
        state = UInt64(bitPattern: Int64(seed)) &* 0x2545_F491_4F6C_DD1D &+ 19
    }

    /// A number from 0 up to `sides`, without it.
    mutating func roll(_ sides: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((mixed ^ (mixed >> 31)) % UInt64(sides))
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
