//! What holding a channel in Chats offers, and in words for how long one is muted.

import PapoFFI
import PapoModel
import SwiftUI

struct ChannelMenu: View {
    let account: OpenAccount
    let channel: FfiChannelItem
    let model: AppModel

    var body: some View {
        if channel.badge.hasUnread {
            Button {
                model.markRead(channel, of: account.id)
            } label: {
                Label("Mark as read", image: "check")
            }
        }
        if let mute = account.mutes[channel.id] {
            Button {
                model.unmute(channel, of: account.id)
            } label: {
                Text("Unmute channel")
                Text(verbatim: mute.end(now: .now).inWords)
                Image("bell")
            }
        } else {
            Menu {
                MuteLengthButtons { model.mute(channel, of: account.id, for: $0) }
            } label: {
                Label("Mute for", image: "bell-off")
            }
        }
    }
}

struct MuteLengthButtons: View {
    let choose: (MuteLength) -> Void

    var body: some View {
        ForEach(MuteLength.allCases, id: \.self) { length in
            Button(length.name) { choose(length) }
        }
    }
}

extension MuteLength {
    fileprivate var name: LocalizedStringKey {
        switch self {
        case .quarterHour: "15 minutes"
        case .hour: "1 hour"
        case .eightHours: "8 hours"
        case .day: "24 hours"
        case .always: "Always"
        }
    }
}

extension MuteEnd {
    fileprivate var inWords: String {
        switch self {
        case .never:
            String(localized: "Stays muted until you turn it back on")
        case .today(let end):
            String(localized: "Back on at \(end.formatted(.messageTime))")
        case .tomorrow(let end):
            String(localized: "Back on tomorrow at \(end.formatted(.messageTime))")
        case .later(let end):
            String(
                localized:
                    "Back on \(end.formatted(.muteDay)) at \(end.formatted(.messageTime))")
        }
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    fileprivate static var muteDay: Date.FormatStyle { .dateTime.day().month(.abbreviated) }
}
