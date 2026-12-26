//! The two sides of a voice channel's page: its messages, and its call.

import PapoFFI
import PapoModel
import SwiftUI

/// In the environment only on the page of a voice channel.
@Observable
final class ChannelSides {
    enum Side {
        case chat, call
    }

    let place: CallPlace
    var shown: Side
    /// How the call's pictures are arranged, which stays while the person reads.
    let stage: CallStage

    init(place: CallPlace, shown: Side, videos: CallVideos) {
        self.place = place
        self.shown = shown
        stage = CallStage(of: videos)
    }
}

/// The page of a channel or a direct conversation. A voice channel's has two sides.
struct ChannelPage: View {
    let account: OpenAccount
    let channelId: String
    let message: ConversationGoal?

    @Environment(AppModel.self) private var model

    var body: some View {
        // Read here and not in the page below, which would be made anew with every change of a channel.
        let channel = account.channels.channels.first { $0.id == channelId }
        SidedPage(
            account: account, place: CallPlace(account: account.id, channelId: channelId),
            message: message, isVoice: channel?.kind == .voice, videos: model.call.videos)
    }
}

/// Opens at the call, which nobody joins by that, or at a message that the person wants to see.
private struct SidedPage: View {
    private let account: OpenAccount
    private let message: ConversationGoal?
    private let isVoice: Bool

    @Environment(AppModel.self) private var model
    @State private var sides: ChannelSides
    /// Coming back from the call leads to the newest message, or where the person left it.
    @State private var sawMessage = false

    init(
        account: OpenAccount, place: CallPlace, message: ConversationGoal?, isVoice: Bool,
        videos: CallVideos
    ) {
        self.account = account
        self.message = message
        self.isVoice = isVoice
        _sides = State(
            initialValue: ChannelSides(
                place: place, shown: message == nil ? .call : .chat, videos: videos))
    }

    var body: some View {
        ZStack {
            if isVoice, sides.shown == .call {
                CallPage(account: account, sides: sides)
            } else {
                ConversationPage(
                    account: account, channelId: sides.place.channelId,
                    message: sawMessage ? nil : message,
                    opensAtNewest: model.settings.opensAtNewest)
            }
        }
        .environment(isVoice ? sides : nil)
        .onChange(of: sides.shown) {
            guard sides.shown == .call else { return }
            sawMessage = true
            // Its messages are gone, and with them what stops it.
            model.closeMedia()
        }
    }
}

struct SidePicker: View {
    let sides: ChannelSides

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // The words of Apple's control beside each other grow no further than this.
        if textSize.isAccessibilitySize {
            choice.pickerStyle(.menu)
        } else {
            choice.pickerStyle(.segmented)
        }
    }

    private var choice: some View {
        @Bindable var sides = sides
        return Picker("Side of the channel", selection: $sides.shown) {
            Text("Chat").tag(ChannelSides.Side.chat)
            Text("Call").tag(ChannelSides.Side.call)
        }
        .labelsHidden()
        .accessibilityIdentifier("channel-side")
    }
}
