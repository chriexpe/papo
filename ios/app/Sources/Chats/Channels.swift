//! One account's channels under their categories.

import PapoFFI
import PapoModel
import SwiftUI

struct Channels: View {
    let account: OpenAccount
    let openPerson: (PeopleShown) -> Void

    var body: some View {
        let sections = account.channels.channels.sections()
        if let trouble = account.facts.connection.trouble {
            // Every start connects first.
            WhenSlow { ConnectionBanner(trouble: trouble) { try? account.session.reconnect() } }
        }
        if !account.channels.isLoaded, sections.isEmpty {
            WhenSlow { ProgressView().frame(maxWidth: .infinity).padding(.top, 48) }
        } else if sections.isEmpty {
            Notice(
                "A little quiet here.", detail: "Your text channels will appear here.",
                icon: "chat"
            )
            .padding(.top, 48)
        }
        ForEach(sections) { section in
            if let name = section.name {
                SectionName(name.uppercased()).accessibilityLabel(Text(verbatim: name))
            }
            ForEach(section.channels, id: \.id) { channel in
                ChannelRow(account: account, channel: channel)
                if channel.kind == .voice {
                    VoiceChannelPeople(
                        account: account, channel: channel, openPerson: openPerson)
                }
            }
        }
    }
}
