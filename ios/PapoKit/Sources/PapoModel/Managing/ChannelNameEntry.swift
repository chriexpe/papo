//! The name of a channel or category while it is written. On one server each has a name of its own.

import Foundation

public struct ChannelNameEntry: Equatable, Sendable {
    public var typed: String
    /// The words were to be saved, and something else has that name.
    public private(set) var isTaken = false

    public init(_ name: String = "") { typed = name }

    /// As it is saved: without the blanks around it.
    private var words: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// After every change: cuts off what a server would not take, and forgets that the words before
    /// were taken.
    public mutating func keepToLimit() {
        typed = typed.limited(to: .channelName)
        isTaken = false
    }

    /// The name to save, given the names of all others. Nil when there is none, or another has it.
    public mutating func accept(beside others: some Sequence<String>) -> String? {
        guard !words.isEmpty else { return nil }
        isTaken = others.contains(words)
        return isTaken ? nil : words
    }
}
