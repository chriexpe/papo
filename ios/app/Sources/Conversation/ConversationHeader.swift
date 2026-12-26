//! What lies over the top of a conversation: the pill with its title, out of which its search grows,
//! and under it the call that runs and why its server cannot be reached.

import PapoFFI
import PapoModel
import SwiftUI

struct ConversationHeader: View {
    let account: OpenAccount
    /// Nil until the account's channels and direct conversations are known.
    let subject: ConversationSubject?
    let search: ConversationSearch
    let actions: MessageActions
    @Binding var topicShown: Bool
    /// How far down the messages are covered while they can be read. Set here.
    @Binding var height: CGFloat
    /// Whether there is nothing to search here, or pinned.
    let isGone: Bool
    /// Whether the person reads older messages or writes, for which the call makes room.
    let isAway: Bool
    let showPins: () -> Void
    let showPeople: () -> Void
    let openHit: (_ hit: SearchHit) -> Void
    let back: () -> Void

    @Environment(AppModel.self) private var model
    /// Of a voice channel.
    @Environment(ChannelSides.self) private var sides: ChannelSides?
    /// The person wants to see the call although they are away. Until they are back.
    @State private var isCallReopened = false

    private var isCallFolded: Bool { isAway && !isCallReopened && model.call.place != nil }

    private var trouble: ConnectionTrouble? { account.facts.connection.trouble }
    private var canBeSearched: Bool { subject != nil && !isGone }

    var body: some View {
        VStack(spacing: 0) {
            top
            // Lies over the messages without covering more of them than itself.
            if let video, video.kind == .camera {
                CallCameraCard(tile: video)
                    .padding(.trailing, 12)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .transition(.blurReplace)
            }
        }
        .animation(.callMotion, value: video)
        .environment(\.showsCallVideo, true)
    }

    /// What of the call shows here, unless the search has the room.
    private var video: FfiTileKey? { search.isOpen ? nil : model.call.videos.besideMessages }

    private var top: some View {
        VStack(spacing: 0) {
            // The search fills the room down to the keyboard.
            TopPill(showsCall: !isCallFolded && !search.isOpen) {
                if search.isOpen, let subject {
                    SearchPanel(
                        search: search, subject: subject, account: account, actions: actions,
                        open: openHit
                    )
                    .transition(.blurReplace)
                } else {
                    VStack(spacing: 0) {
                        title
                        if let video, video.kind == .screen {
                            CallScreenInPill(tile: video).transition(.blurReplace)
                        }
                    }
                    .transition(.blurReplace)
                }
            }
            if let trouble {
                ConnectionPill(trouble: trouble) {
                    // Refused only while the SDK is asking already.
                    try? account.session.reconnect()
                }
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: trouble == nil)
        .onGeometryChange(for: CGFloat?.self) { [isOpen = search.isOpen] proxy in
            // The messages stay where they are behind the search.
            isOpen ? nil : proxy.size.height
        } action: { height in
            if let height { self.height = height }
        }
        .onChange(of: isGone) {
            if isGone { search.fold() }
        }
        .onChange(of: isAway) {
            if !isAway { isCallReopened = false }
        }
    }

    @ViewBuilder private var title: some View {
        if let sides {
            VoiceChannelTitle(
                account: account, sides: sides, unfoldCall: unfoldCall, back: back
            ) {
                ConversationTools(
                    showSearch: canBeSearched ? { showSearch() } : nil,
                    showPins: isGone ? nil : showPins, showPeople: showPeople)
            }
        } else {
            ConversationTitle(
                subject: subject, topicShown: $topicShown, unfoldCall: unfoldCall,
                showSearch: canBeSearched ? { showSearch() } : nil,
                showPins: isGone ? nil : showPins, showPeople: showPeople, back: back)
        }
    }

    /// Nil while the call has its row.
    private var unfoldCall: (() -> Void)? {
        isCallFolded ? { isCallReopened = true } : nil
    }

    private func showSearch() {
        topicShown = false
        search.open()
    }
}
