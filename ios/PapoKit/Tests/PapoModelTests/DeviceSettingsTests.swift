//! What the person chose is still chosen when the app starts again, and what was not has its default.

import Foundation
import PapoModel
import Testing

@MainActor struct DeviceSettingsTests {
    private let name = "DeviceSettingsTests." + UUID().uuidString

    @Test func startsWithTheDefaults() throws {
        try withStore { store in
            #expect(DeviceSettings(store: store).showsHourglass)
        }
    }

    @Test func aChoiceOutlivesTheApp() throws {
        try withStore { store in
            DeviceSettings(store: store).showsHourglass = false
            #expect(!DeviceSettings(store: store).showsHourglass)
        }
    }

    @Test func theLayoutOfMessagesOutlivesTheApp() throws {
        try withStore { store in
            var chosen = MessageLook()
            chosen.spacing = .extraCompact
            chosen.groupsMessages = false
            chosen.showsTimes = false
            DeviceSettings(store: store).messages = chosen
            #expect(DeviceSettings(store: store).messages == chosen)
        }
    }

    @Test func textIsNeverMoreStepsAwayThanCanBeChosen() throws {
        try withStore { store in
            #expect(DeviceSettings(store: store).textSizeSteps == 0)
            store.set(9, forKey: "settings.textSizeSteps")
            #expect(DeviceSettings(store: store).textSizeSteps == 3)
        }
    }

    @Test func somethingElseUnderTheNameIsNoChoice() throws {
        try withStore { store in
            store.set("no", forKey: "settings.showsHourglass")
            #expect(DeviceSettings(store: store).showsHourglass)
        }
    }

    private func withStore(_ body: (UserDefaults) throws -> Void) throws {
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        try body(store)
    }
}
