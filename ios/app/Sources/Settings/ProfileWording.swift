//! The words for what a person changes about themselves.

import PapoFFI
import PapoModel
import SwiftUI

extension OwnPresence {
    var name: String {
        switch self {
        case .available: String(localized: "Available")
        case .away: String(localized: "Away")
        case .busy: String(localized: "Busy")
        }
    }
}

extension ProfileText {
    /// The row that changes it.
    var setting: Setting {
        switch self {
        case .displayName: .displayName
        case .statusMessage: .statusMessage
        case .about: .about
        case .typingPhrase: .typingPhrase
        }
    }
}

typealias ProfileSaving = ChangeSaving<ProfileChange>

extension ProfileChange: SavableChange {
    func carryOut(for account: OpenAccount) async throws {
        try await account.ownProfile.carryOut(self)
    }

    var problem: LocalizedStringResource {
        switch self {
        case .presence: "Couldn’t change your presence."
        case .text(.displayName, _): "Couldn’t save your display name."
        case .text(.statusMessage, _): "Couldn’t save your status message."
        case .text(.about, _): "Couldn’t save what you wrote about yourself."
        case .text(.typingPhrase, _): "Couldn’t save your typing phrase."
        case .photo: "Couldn’t save your photo."
        case .banner: "Couldn’t save your banner."
        case .noBanner: "Couldn’t remove your banner."
        }
    }
}
