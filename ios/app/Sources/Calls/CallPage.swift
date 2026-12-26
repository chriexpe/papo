//! The call of a voice channel on a page of its own: who is there, and the buttons to join it or to
//! take part. Opening it joins nothing, and nobody is told.

import PapoFFI
import PapoModel
import SwiftUI

struct CallPage: View {
    let account: OpenAccount
    let sides: ChannelSides

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var person: CallPersonShown?
    @State private var footHeight: CGFloat = 0
    /// The picture that has the screen for itself.
    @State private var alone: FfiTileKey?

    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        Group {
            if let alone, showsPictures {
                CallAlone(tile: alone) { self.alone = nil }
            } else if showsPictures, heightClass == .compact {
                CallSideways(
                    account: account, place: place, stage: sides.stage, open: show,
                    showAlone: { alone = $0 })
            } else {
                upright
            }
        }
        .screenGround(.content)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .callPersonPanel($person, of: account)
        .turnsWithThePhone(showsPictures)
        .onChange(of: model.call.videos.tiles) { _, tiles in
            if let alone, !tiles.contains(alone) { self.alone = nil }
        }
    }

    private var upright: some View {
        Group {
            if showsPictures { stage } else { room }
        }
        .safeAreaBar(edge: .top) { header }
        .safeAreaBar(edge: .bottom) {
            CallFoot(place: place, access: access)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    footHeight = height
                }
        }
        .talkButtonClears(footHeight)
    }

    private func show(_ person: FfiCallPerson) { self.person = CallPersonShown(person: person) }

    /// While somebody shows something.
    private var stage: some View {
        VStack(spacing: CallStage.gap) {
            CallCaption(place: place)
            CallStageView(
                account: account, place: place, stage: sides.stage, open: show,
                showAlone: { alone = $0 })
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var room: some View {
        GeometryReader { room in
            ScrollView {
                VStack(spacing: 0) {
                    CallCaption(place: place).padding(.bottom, 20)
                    Spacer(minLength: 0)
                    if people.isEmpty {
                        if access != .unknown, !isHere { nobody }
                    } else {
                        CallRoom(people: people, account: account, open: show)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: room.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var place: CallPlace { sides.place }

    private var isHere: Bool { model.call.place == place }

    /// Somebody shows something.
    private var showsPictures: Bool { isHere && !model.call.videos.tiles.isEmpty }

    private var access: FfiVoiceCapability { account.rooms.access(to: place.channelId) }

    private var people: [FfiCallPerson] {
        model.call.people(in: place, of: account.rooms)?.people ?? []
    }

    private var header: some View {
        VStack(spacing: 0) {
            // What the row says of this call is on the page already.
            TopPill(showsCall: !isHere && model.call.phase != .over(place)) {
                VoiceChannelTitle(account: account, sides: sides, back: { dismiss() }) {}
            }
            if let trouble = account.facts.connection.trouble {
                ConnectionPill(trouble: trouble) {
                    // Refused only while the SDK is asking already.
                    try? account.session.reconnect()
                }
            }
        }
    }

    private var nobody: some View {
        VStack(spacing: 8) {
            Text("Nobody’s in the call").font(.headline)
            if access == .allowed {
                Text("Join to start it. People here are told nothing until you do.")
                    .font(.subheadline)
                    .foregroundStyle(Color.papoMuted)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("call-empty")
    }
}

/// Which channel this is and on which server, or how the call goes when that needs saying.
private struct CallCaption: View {
    let place: CallPlace

    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            if trouble != nil, trouble != .weak {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            }
            words
        }
        .font(.subheadline)
        .multilineTextAlignment(.center)
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("call-caption")
    }

    @ViewBuilder private var words: some View {
        if let trouble {
            Text(verbatim: trouble.words).foregroundStyle(trouble.colour)
        } else if let after = model.call.after(place), let setback = after.setback {
            Text(verbatim: setback.words)
                .foregroundStyle(after.failed ? Color.papoDangerText : .secondary)
        } else {
            let names = [model.channelName(of: place), model.serverName(of: place.account)]
            Text(verbatim: names.compactMap(\.self).joined(separator: " · "))
                .foregroundStyle(Color.papoMuted)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var trouble: FfiCallTrouble? {
        guard model.call.place == place, case .trouble(let trouble) = model.call.line else {
            return nil
        }
        return trouble
    }
}
