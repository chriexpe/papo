//! Invented servers, people and messages.

import SwiftUI

struct Person: Identifiable, Hashable {
    let name: String
    let symbol: String
    let colour: Color
    var presence = Presence.available

    var id: String { name }

    var handle: String { "@" + name.split(separator: " ")[0].lowercased() }

    static let rowan = Person(name: "Rowan Vale", symbol: "frying.pan.fill", colour: .blue)
    static let mara = Person(name: "Mara Quill", symbol: "leaf.fill", colour: .orange)
    static let tomas = Person(name: "Tomas Reed", symbol: "fish.fill", colour: .teal)
    static let ines = Person(
        name: "Ines Bako", symbol: "carrot.fill", colour: .green, presence: .away)
    static let priya = Person(name: "Priya Sol", symbol: "moon.stars.fill", colour: .indigo)
    static let jonah = Person(
        name: "Jonah Pike", symbol: "sailboat.fill", colour: .brown, presence: .offline)

    static let online = [rowan, mara, tomas, ines, priya]
    static let offline = [jonah]
}

struct Channel: Identifiable, Hashable {
    let name: String
    let topic: String
    var mentions = 0
    var unread = false

    var id: String { name }

    static let groups: [(name: String, channels: [Channel])] = [
        (
            "Kitchen",
            [
                Channel(name: "tonight", topic: "Doors at eight", mentions: 1, unread: true),
                Channel(name: "menus", topic: "What we cook and when", unread: true),
                Channel(name: "market-run", topic: "Lists and lifts"),
            ]
        ),
        (
            "Around the table",
            [
                Channel(name: "photos", topic: "Plates, mostly"),
                Channel(name: "leftovers", topic: "Who takes what home"),
            ]
        ),
    ]
}

struct Reaction: Identifiable {
    let emoji: String
    let count: Int
    var isYours = false

    var id: String { emoji }
}

struct Message: Identifiable {
    let id: Int
    let author: Person
    let time: String
    let text: String
    var picture = false
    /// Starts a new run of one author's messages.
    var starts = true
    /// The text of the message this one replies to.
    var quote: String?
    var reactions: [Reaction] = []
    var mentionsYou = false
    var failed = false

    /// Arrived while the person was away. The conversation opens past them.
    static let skipped = Array(101...132)

    static let tonight = beforeLeaving + whileAway + today

    private static let beforeLeaving = [
        Message(
            id: 1, author: .mara, time: "21:14",
            text: "Menu for Wednesday is up. Eight seats left.",
            reactions: [Reaction(emoji: "🎉", count: 4, isYours: true)]),
        Message(id: 2, author: .priya, time: "21:20", text: "I can take the door until nine."),
    ]

    private static let whileAway = zip(skipped, linesWhileAway).map { id, line in
        Message(id: id, author: line.author, time: line.time, text: line.text)
    }

    /// Enough to fill several screens, so that catching up takes some scrolling.
    private static let linesWhileAway: [(author: Person, time: String, text: String)] = [
        (.ines, "21:32", "Tart or sorbet?"),
        (.mara, "21:33", "Tart. Always the tart."),
        (.tomas, "21:40", "I can bring four folding chairs."),
        (.priya, "21:46", "Bring six, two of ours wobble."),
        (.tomas, "21:47", "Six it is."),
        (.ines, "21:55", "Do we still have the blue plates?"),
        (.mara, "21:58", "Eleven of them. One went in March."),
        (.priya, "22:05", "I’ll help with the long table."),
        (.tomas, "22:12", "The van is booked until noon."),
        (.ines, "22:15", "Then the market has to be early."),
        (.mara, "22:16", "Seven, at the fish end."),
        (.tomas, "22:18", "I will be the one holding coffee."),
        (.priya, "22:30", "Can someone check the oven light?"),
        (.ines, "22:34", "It flickers, but it works."),
        (.mara, "09:02", "Two more seats went overnight. Six left."),
        (.ines, "09:10", "One of them can’t have nuts."),
        (.mara, "09:12", "Noted. No almonds in the base, then."),
        (.tomas, "09:40", "Hazelnuts are out too?"),
        (.ines, "09:41", "Everything with a shell."),
        (.priya, "10:05", "Pistachio is a nut in disguise."),
        (.tomas, "10:07", "Crossed off."),
        (.mara, "10:30", "Bread is rising. Nobody slam the door."),
        (.ines, "10:44", "Sorry in advance."),
        (.priya, "11:15", "Candles or the string of lamps?"),
        (.mara, "11:18", "Lamps. The candles made people sleepy."),
        (.tomas, "11:32", "I found the long extension cord."),
        (.priya, "11:33", "Then the lamps can go by the window."),
        (.ines, "11:50", "The dessert spoons are in the wrong drawer."),
        (.mara, "11:52", "They have always been in the wrong drawer."),
        (.priya, "12:20", "The speakers are charged."),
        (.tomas, "12:41", "Leaving for the market again, we need dill."),
        (.ines, "12:43", "And lemons. Many lemons."),
    ]

    private static let today = [
        Message(
            id: 3, author: .tomas, time: "17:42", text: "Market run done. The lemons are enormous."),
        Message(id: 4, author: .tomas, time: "17:43", text: "", picture: true, starts: false),
        Message(
            id: 5, author: .tomas, time: "17:44", text: "Two bunches of dill as well.",
            starts: false),
        Message(
            id: 6, author: .ines, time: "17:51", text: "Save me three for the tart.",
            quote: "Market run done. The lemons are enormous.",
            reactions: [
                Reaction(emoji: "🍋", count: 3, isYours: true), Reaction(emoji: "👍", count: 1),
            ]),
        Message(
            id: 7, author: .mara, time: "17:53", text: "can you bring the big pot?",
            mentionsYou: true),
        Message(id: 8, author: .rowan, time: "17:55", text: "Yes, leaving at six."),
        Message(
            id: 9, author: .rowan, time: "17:56", text: "Do we need the second burner?",
            starts: false,
            failed: true),
    ]
}

struct Server: Identifiable, Hashable {
    let name: String
    let address: String
    let people: String
    let symbol: String
    let colour: Color

    var id: String { name }

    static let all = [
        Server(
            name: "Night Kitchen", address: "kitchen.example", people: "5 online · 6 people",
            symbol: "moon.fill",
            colour: .indigo),
        Server(
            name: "Harbour Rowing", address: "rowing.example", people: "5 online · 31 people",
            symbol: "sailboat.fill",
            colour: .cyan),
        Server(
            name: "Pixel Allotment", address: "allotment.example", people: "3 online · 19 people",
            symbol: "carrot.fill",
            colour: .green),
    ]
}
