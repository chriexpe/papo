//! What the demo remembers while it runs: the chosen place, the open pages, the sample
//! call and the few settings that work.

import SwiftUI

enum Place: String, CaseIterable, Identifiable {
    case chats, direct, activity, servers

    var id: Self { self }

    var name: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .chats: "hash"
        case .direct: "chat"
        case .activity: "bell"
        case .servers: "stack"
        }
    }

    var badge: Int {
        switch self {
        case .chats, .direct: 0
        case .activity: 3
        case .servers: 1
        }
    }
}

/// Which messages of a server's channels notify.
enum Notifications: String, CaseIterable {
    case all = "All messages"
    case mentions = "Mentions only"
    case off = "Off"
}

enum Presence: String, Identifiable {
    case available = "Available"
    case away = "Away"
    case busy = "Busy"
    case offline = "Offline"

    /// What a person can choose for themselves here.
    static let choices: [Presence] = [.available, .away, .busy]

    var id: Self { self }
}

enum Theme: String, CaseIterable, Identifiable {
    case system = "Follow the system"
    case light = "Light"
    case graphite = "Graphite"

    var id: Self { self }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .graphite: .dark
        }
    }
}

enum CallState {
    case none
    case running
    /// Just left: the row offers Rejoin until the person moves on.
    case left
}

@Observable
final class LookModel {
    var place: Place = .chats {
        didSet { moveOn() }
    }
    private var pages: [Place: [Page]] = [:] {
        didSet { moveOn() }
    }
    var call: CallState = .running
    var callActionsShown = false
    var microphoneOn = true
    var notifications: Notifications = .mentions
    var presence: Presence = .available
    var theme: Theme = .system

    func open(_ page: Page) {
        self[pagesOver: place].append(page)
    }

    func presence(of person: Person) -> Presence {
        person == .rowan ? presence : person.presence
    }

    /// The pages pushed over a place, the newest last.
    subscript(pagesOver place: Place) -> [Page] {
        get { pages[place, default: []] }
        set { pages[place] = newValue }
    }

    func leaveCall() {
        callActionsShown = false
        call = .left
    }

    /// The person turned to something else.
    func moveOn() {
        callActionsShown = false
        if call == .left { call = .none }
    }
}
