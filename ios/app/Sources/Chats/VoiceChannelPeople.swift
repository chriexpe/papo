//! The people in a voice channel, right under its row in Chats: a few of them, with what they turned
//! off or show, and how many more there are.

import PapoFFI
import PapoModel
import SwiftUI

struct VoiceChannelPeople: View {
    let account: OpenAccount
    let channel: FfiChannelItem
    let openPerson: (PeopleShown) -> Void

    private static let most = 5

    @Environment(AppModel.self) private var model

    var body: some View {
        let place = CallPlace(account: account.id, channelId: channel.id)
        if let people = model.call.people(in: place, of: account.rooms)?.first(Self.most) {
            ForEach(people.shown, id: \.userId) { person in
                Button {
                    openPerson(PeopleShown(account: account, person: person.userId))
                } label: {
                    row(person)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: person.spoken))
                .accessibilityIdentifier("voice-person")
            }
            if people.more > 0 {
                Button {
                    model.navigation.open(
                        .conversation(account: account.id, channelId: channel.id))
                } label: {
                    Text("\(people.more) more")
                        .font(.subheadline)
                        .foregroundStyle(Color.papoMuted)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.leading, Self.indent)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("voice-more")
            }
        }
    }

    /// Under the channel's name.
    private static let indent: CGFloat = 68

    private func row(_ person: FfiCallPerson) -> some View {
        HStack(spacing: 10) {
            CallFace(person: person, size: 22, account: account)
            Text(verbatim: person.shownName)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            CallMarks(person: person)
        }
        .padding(.leading, Self.indent)
        .padding(.trailing, 12)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
