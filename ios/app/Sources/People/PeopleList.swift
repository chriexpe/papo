//! Everyone on a server who is not banned: first those who are there, then the others. While nobody
//! knows who is there, all of them by name.

import PapoFFI
import PapoModel
import SwiftUI

struct PeopleList: View {
    let account: OpenAccount

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                switch account.facts.roster.listing {
                case .loading:
                    WhenSlow { ProgressView().frame(maxWidth: .infinity).padding(.top, 48) }
                case .ungrouped(let everyone):
                    rows(everyone)
                case .grouped(let online, let offline):
                    if !online.isEmpty {
                        SectionName(String(localized: "Online · \(online.count)"))
                        rows(online)
                    }
                    if !offline.isEmpty {
                        SectionName(String(localized: "Offline · \(offline.count)"))
                        rows(offline)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .setsPanelHeight()
    }

    private func rows(_ people: [FfiListedMember]) -> some View {
        ForEach(people, id: \.member.id) { person in
            PersonRow(person: person, account: account)
                .blockRow(
                    isFirst: person.member.id == people.first?.member.id,
                    isLast: person.member.id == people.last?.member.id)
        }
    }
}

private struct PersonRow: View {
    let person: FfiListedMember
    let account: OpenAccount

    var body: some View {
        let name = account.people.shownName(of: person.member.id)
        NavigationLink(value: person.member.id) {
            Row(name: name, line: person.status ?? person.presence?.name ?? "", colour: colour) {
                Tile(
                    name: name, size: 36, picture: .userAvatar(user: person.member.id),
                    account: account
                )
                .presence(person.presence, on: 36)
            } mark: {
                UnreadMark(badge: .none)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: spoken.joined(separator: ", ")))
        .accessibilityIdentifier("person-row")
    }

    /// The mark on the picture is a word here.
    private var spoken: [String] {
        let name = account.people.shownName(of: person.member.id)
        return [name, person.presence?.name, person.status].compactMap(\.self)
    }

    /// Whoever is not there steps back, also from the colour of their role.
    private var colour: Color {
        if person.presence == .offline { return .papoMuted }
        return person.member.nameColour.map(Color.init(chosen:)) ?? .primary
    }
}
