//! What is tried: where the list opens, what then happens to it, and by which rule each of these
//! moments is judged. One launch of the app runs one scenario, named by the UI test.

import Foundation

/// Where the list goes when it is told to.
enum Place: Equatable {
    /// The last message rests on the composer.
    case newest
    /// A message, its top so many points below the title. Negative: the title covers part of it.
    case message(Int, below: CGFloat)
}

/// What has to hold in every frame of a moment.
enum Rule {
    /// The list is at its place from the first frame that shows it, or does not move at all.
    case still
    /// The rows keep their distance from the composer, wherever that is.
    case withComposer
    /// The rows go one way, from where they were to where they end.
    case oneWay
    /// The rows go with the finger, and a fling goes on by itself: no frame moves them further or
    /// less far.
    case unbroken
}

/// What the app does by itself in a moment.
enum Change: Equatable {
    case go(Place)
    case insertOlder
    case append
    case addCardsAbove
    case setDraft(String)
    case closeKeyboard
    /// Nothing is drawn for a tenth of a second.
    case stall
}

/// What the app waits for, before the change or to know that the test's finger was there.
enum Cue {
    case nothing
    case arrival
    case keyboard
    case drag
    case fling
    /// A fling that has less than 500 points left to the first message. A place and not a time,
    /// because on slow frames it would soon be past that message.
    case flingToOldest
    case menu

    /// How long it has to last, in seconds: a menu takes a moment to open.
    var seconds: Double { self == .menu ? 0.7 : 0 }
}

/// One thing that happens to the list, measured by itself.
struct Moment {
    let name: String
    let rule: Rule
    /// Where the list has to be in the end. Without one, the rule says it all.
    var place: Place?
    var cue = Cue.nothing
    var change: Change?
}

enum Scenario: String {
    case newest, short, saved, savedLate, unseen, stall, older, keyboard, keyboardReading, draft
    case cards, arrival, arrivalReading, jump, menu

    var messageCount: Int { self == .short ? 200 : 10_000 }

    /// The first moment is always the page coming in, with the list at this place.
    var opening: Place {
        switch self {
        case .saved, .unseen, .stall, .keyboardReading, .cards: .message(1_200, below: -60)
        case .savedLate: .message(9_900, below: -60)
        // About 900 points below the first message: a fling is under way before it gets there, and
        // goes past it.
        case .older: .message(8, below: 0)
        default: .newest
        }
    }

    var moments: [Moment] {
        switch self {
        case .newest, .short, .saved, .savedLate:
            []
        case .unseen:
            [Moment(name: "fling to newer rows", rule: .unbroken, cue: .fling)]
        case .stall:
            [Moment(name: "fling over a stall", rule: .unbroken, cue: .fling, change: .stall)]
        case .older:
            [
                Moment(
                    name: "older rows in a fling", rule: .unbroken, cue: .flingToOldest,
                    change: .insertOlder)
            ]
        case .keyboard: keyboard(place: .newest)
        case .keyboardReading: keyboard(place: nil)
        case .draft:
            [
                Moment(
                    name: "draft grows", rule: .withComposer, place: .newest,
                    change: .setDraft("The big pot,\nthe lids\nand both ladles")),
                Moment(
                    name: "draft sent", rule: .withComposer, place: .newest,
                    change: .setDraft("")),
            ]
        case .cards:
            [
                Moment(name: "cards above", rule: .still, change: .addCardsAbove),
                Moment(name: "drag to them", rule: .unbroken, cue: .drag),
            ]
        case .arrival:
            [Moment(name: "arrival at the end", rule: .oneWay, place: .newest, change: .append)]
        case .arrivalReading:
            [
                Moment(name: "drag away", rule: .unbroken, cue: .drag),
                Moment(name: "arrival while reading", rule: .still, change: .append),
            ]
        case .jump:
            [
                jump("jump far back", to: .message(2_000, below: 0)),
                jump("back to newest", to: .newest),
            ]
        case .menu:
            [Moment(name: "arrival under a menu", rule: .still, cue: .menu, change: .append)]
        }
    }

    /// Several times: the Simulator can stand still while a keyboard comes, and then shows nothing of
    /// its way.
    private func keyboard(place: Place?) -> [Moment] {
        let once = [
            Moment(name: "keyboard opens", rule: .withComposer, place: place, cue: .keyboard),
            Moment(
                name: "keyboard closes", rule: .withComposer, place: place, change: .closeKeyboard),
        ]
        return once + once + once + once
    }

    private func jump(_ name: String, to place: Place) -> Moment {
        Moment(name: name, rule: .still, place: place, change: .go(place))
    }
}
