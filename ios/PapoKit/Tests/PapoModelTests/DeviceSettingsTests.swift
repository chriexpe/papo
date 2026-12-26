//! What the person chose is still chosen when the app starts again, and what was not has its default.

import Foundation
import PapoModel
import Testing

@MainActor struct DeviceSettingsTests {
    private let name = "DeviceSettingsTests." + UUID().uuidString

    @Test func startsWithTheDefaults() throws {
        try withStore { store in
            let settings = DeviceSettings(store: store)
            #expect(settings.showsHourglass && settings.opensAtNewest && settings.animatesPictures)
            #expect(!settings.sendsOnReturn && !settings.showsDescription)
            #expect(!settings.anonymizesAttachments && settings.offersVoiceMessages)
            #expect(settings.cardLinks == .inCard && settings.separatesGifButton)
            // The SDK's own, which it starts with.
            #expect(settings.videoSpace.bytes == 512 * 1024 * 1024)
        }
    }

    @Test func aChoiceOutlivesTheApp() throws {
        try withStore { store in
            let before = DeviceSettings(store: store)
            before.showsHourglass = false
            before.opensAtNewest = false
            before.animatesPictures = false
            before.offersVoiceMessages = false
            before.separatesGifButton = false
            before.sendsOnReturn = true
            before.showsDescription = true
            before.anonymizesAttachments = true
            before.videoSpace = .none
            before.cardLinks = .oneLine
            let after = DeviceSettings(store: store)
            #expect(!after.showsHourglass && !after.opensAtNewest && !after.animatesPictures)
            #expect(after.sendsOnReturn && after.showsDescription && after.anonymizesAttachments)
            #expect(!after.offersVoiceMessages && !after.separatesGifButton)
            #expect(after.videoSpace == .none && after.cardLinks == .oneLine)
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

    @Test func whatWasChosenAboutCallsOutlivesTheApp() throws {
        try withStore { store in
            var chosen = VoiceSettings()
            chosen.call.outputVolumePercent = 120
            chosen.talkSide = .left
            DeviceSettings(store: store).voice = chosen
            #expect(DeviceSettings(store: store).voice == chosen)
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
            store.set("sideways", forKey: "settings.cardLinks")
            store.set(300, forKey: "settings.videoSpaceMegabytes")
            let settings = DeviceSettings(store: store)
            #expect(settings.showsHourglass && settings.cardLinks == .inCard)
            #expect(settings.videoSpace == .half)
        }
    }

    private func withStore(_ body: (UserDefaults) throws -> Void) throws {
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        try body(store)
    }
}
