//! Who you are on this server, and everything about that which you can change.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfileSettings: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var profile: PersonProfile
    @State private var saving = ProfileSaving()
    @State private var picking = PicturePicking()
    /// The text whose panel is open.
    @State private var written: ProfileText?

    init(account: OpenAccount) {
        self.account = account
        _profile = State(
            initialValue: PersonProfile(session: account.session, userId: account.id.userId))
    }

    var body: some View {
        SettingsPage(name: SettingsPlace.profile.name) {
            Section {
                ProfileCard(userId: account.id.userId, facts: profile.facts, account: account)
                    .bareRow()
            } footer: {
                if isMissing {
                    FeedbackLineView(
                        line: FeedbackLine(
                            text: "Couldn’t load the whole profile.", action: .tryAgain),
                        tryAgain: readAgain)
                }
            }
            Section {
                row(.photo)
                row(.banner)
            }
            Section {
                row(.displayName)
                row(.statusMessage)
                row(.about)
            }
            Section("When you type") { row(.typingPhrase) }
        }
        .task { await profile.stay() }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .sheet(item: $written) { text in
            ProfileTextPanel(entry: entry(of: text), account: account) { save(text, $0) }
        }
        .picksPictures(with: picking, for: account) { saving.save($0, of: account, in: model) }
    }

    /// Without a connection, too, the rows of the texts wait for what they say now.
    private var isMissing: Bool {
        profile.hasFailed
            || profile.facts == nil && account.facts.connection.trouble == .offline
    }

    private func readAgain() {
        if account.facts.connection.trouble == nil {
            profile.retry()
        } else {
            // It is read as soon as there is a connection.
            try? account.session.reconnect()
        }
    }

    private func row(_ picture: ProfilePicture) -> some View {
        ProfilePictureRow(
            picture: picture, profile: profile.facts, saving: saving, picking: picking,
            account: account
        )
        .settingsRow(picture.setting)
    }

    // MARK: - The texts

    private func row(_ text: ProfileText) -> some View {
        let part = ProfileChange.Part.text(text)
        return ProfileRow(part: part, saving: saving, account: account, profile: profile.facts) {
            Button {
                written = text
            } label: {
                ProfileRowLabel(
                    setting: text.setting, line: line(of: text), icon: "edit",
                    isChanging: account.ownProfile.isChanging(part))
            }
            .buttonStyle(.plain)
            // Nobody can change what they have not seen.
            .disabled(profile.facts == nil)
            .accessibilityIdentifier("profile-row")
        }
        .settingsRow(text.setting)
    }

    private var ownName: String { account.people.shownName(of: account.id.userId) }

    /// Nil while nobody knows what it says.
    private func line(of text: ProfileText) -> String? {
        guard profile.facts != nil else { return nil }
        let words = text.words(in: profile.facts)
        return switch text {
        case .typingPhrase: TypingLine(name: ownName, phrase: words).words
        case .displayName, .statusMessage, .about: words ?? String(localized: "Not set")
        }
    }

    /// What did not go through is there again, to be saved as it is or after another look.
    private func entry(of text: ProfileText) -> ProfileTextEntry {
        if case .text(_, let words) = saving.failure(of: .text(text))?.change {
            return ProfileTextEntry(text, words: words)
        }
        return ProfileTextEntry(text, words: text.words(in: profile.facts))
    }

    private func save(_ text: ProfileText, _ words: String) {
        guard words != (text.words(in: profile.facts) ?? "") else {
            return saving.forgetFailure(of: .text(text))
        }
        saving.save(.text(text, words), of: account, in: model)
    }
}
