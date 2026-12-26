//! The buttons of the call outside of Papo. iOS runs them inside the app, which goes on during a call and
//! says there what they do.

import AppIntents

@MainActor
enum CallCommands {
    static var onMicrophone: ((_ isOn: Bool) async -> Void)?
    static var onLeave: (() async -> Void)?

    static func setMicrophone(on isOn: Bool) async { await onMicrophone?(isOn) }

    static func leave() async { await onLeave?() }
}

struct SetCallMicrophone: LiveActivityIntent {
    static let title: LocalizedStringResource = "Microphone"
    static let isDiscoverable = false

    @Parameter(title: "Microphone") var isOn: Bool

    init() {}

    init(isOn: Bool) { self.isOn = isOn }

    func perform() async throws -> some IntentResult {
        await CallCommands.setMicrophone(on: isOn)
        return .result()
    }
}

struct LeaveCall: LiveActivityIntent {
    static let title: LocalizedStringResource = "Leave call"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await CallCommands.leave()
        return .result()
    }
}
