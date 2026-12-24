//! A conversation under the top pill: the call is the pill's second row at the newest message, and
//! folds into the title row while the person reads older ones or types.

import SwiftUI

struct ConversationScreen: View {
    let channel: Channel

    @Environment(LookModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var newest = NewestMessage()
    @State private var catchUp = CatchUp(skipped: Message.skipped)
    @State private var draft = ""
    @State private var callReopened = false
    @State private var topicShown = false
    @State private var people: PeoplePanel?
    @State private var opensYou = false
    @State private var pinsShown = false
    @State private var deleting: Message?
    @State private var shown: [Message.ID] = []
    @FocusState private var typing: Bool

    private var away: Bool { newest.isAway || typing }
    private var folded: Bool { away && !callReopened && model.call == .running }

    var body: some View {
        // Its `scrollTo` goes once. A `ScrollPosition` would keep its target and go there again when
        // the keyboard opens.
        ScrollViewReader { place in
            list(place)
                .overlay { TopFade(colour: .papoContent) }
                .overlay(alignment: .top) { Halo(edge: .top, strength: catchUp.above) }
                .overlay(alignment: .bottom) { Halo(edge: .bottom, strength: catchUp.below) }
                .overlay(alignment: .bottomTrailing) { shortcuts(place) }
        }
        // Room for the title row and its gap alone. A bar that grows moves the messages, so the topic
        // and the call lie over them, and what reaches out of a bar takes no taps.
        .safeAreaBar(edge: .top) { Color.clear.frame(height: 62) }
        .overlay(alignment: .top) {
            TopPill(folded: folded) { title }
        }
        .safeAreaBar(edge: .bottom) {
            Composer(channel: channel, draft: $draft, typing: $typing)
        }
        .screenColour(.papoContent)
        .toolbarVisibility(.hidden, for: .navigationBar)
        // iOS may drop a page that is pushed while a sheet is still closing.
        .sheet(item: $people, onDismiss: { openYouIfAsked() }) { panel in
            PeopleSheet(panel: panel) { opensYou = true }
        }
        .sheet(isPresented: $pinsShown) { PinsSheet() }
        .sheet(item: $deleting) { DeleteSheet(message: $0) }
    }

    private func list(_ place: ScrollViewProxy) -> some View {
        ScrollView {
            // Not lazy: a lazy stack guesses the heights of rows it has not shown, and on iOS 26 it
            // opened the list far from its end.
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Message.tonight) { message in
                    if message.id == Message.skipped.first { NewMessagesLine() }
                    MessageRow(
                        message: message, openProfile: { people = .person(message.author) },
                        delete: { deleting = message })
                }
            }
            .scrollTargetLayout()
            // The first message ever can be scrolled out from under the call.
            .padding(.top, 54)
            .padding(.bottom, 8)
            .background { NewestMessageKeeper(newest: newest) }
        }
        // Without the role for size changes: `NewestMessage` answers those.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .onScrollTargetVisibilityChange(idType: Message.ID.self, threshold: 0.6) { shown in
            self.shown = shown
            readShown()
        }
        .onScrollPhaseChange { _, phase in
            newest.changed(to: phase)
            readShown()
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: newest.isAway) { readShown() }
        .onChange(of: away) {
            if !away { callReopened = false }
        }
    }

    private func glide(to message: Message.ID, _ place: ScrollViewProxy) {
        // What the pill shows below its title would lie over that message.
        model.moveOn()
        callReopened = false
        withAnimation(.bouncy(duration: 0.45)) { topicShown = false }
        newest.leave()
        withAnimation(.smooth) { place.scrollTo(message, anchor: .top) }
    }

    private func openYouIfAsked() {
        guard opensYou else { return }
        opensYou = false
        model.open(.you)
    }

    /// Messages that only fly past on the way to another one are not read, and neither is the one
    /// that the topic or the call lies over.
    private func readShown() {
        guard !newest.isPassingBy else { return }
        let all = Message.tonight.map(\.id)
        let isCovering = topicShown || (model.call != .none && !folded)
        let covered = isCovering ? all.first(where: shown.contains) : nil
        catchUp.saw(shown.filter { $0 != covered }, in: all)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                IconButton("chevron-left", "Back") { dismiss() }
                Button {
                    withAnimation(.bouncy(duration: 0.45)) { topicShown.toggle() }
                } label: {
                    Text(channel.name)
                        .font(.headline)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("title")
                if folded {
                    CallCapsule { callReopened = true }
                        .transition(.blurReplace)
                }
                IconButton("search", "Search")
                IconButton("pin", "Pinned messages") { pinsShown = true }
                IconButton("members", "Community members") { people = .everyone }
            }
            .padding(.horizontal, 5)
            .frame(minHeight: 54)
            if topicShown {
                Text(channel.topic)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 53)
                    .padding([.trailing, .bottom], 14)
                    .transition(.blurReplace)
            }
        }
    }

    private func shortcuts(_ place: ScrollViewProxy) -> some View {
        CatchUpButtons(catchUp: catchUp, atNewest: !newest.isAway) {
            guard let oldest = catchUp.skipped.first else { return }
            glide(to: oldest, place)
        } goToNewest: {
            newest.comeBack()
        } clear: {
            catchUp.clear()
        }
        .padding(.trailing, 18)
        .padding(.bottom, 8)
    }
}

private struct NewMessagesLine: View {
    var body: some View {
        HStack(spacing: 10) {
            line
            Text("New messages")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(.tint.opacity(0.14), in: .capsule)
                .fixedSize()
            line
        }
        .foregroundStyle(.tint)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var line: some View {
        Rectangle().fill(.tint.opacity(0.45)).frame(height: 1)
    }
}
