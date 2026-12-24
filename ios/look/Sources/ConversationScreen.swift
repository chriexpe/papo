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
    /// The message that the hourglass is taking the list to.
    @State private var goal: Message.ID?
    @FocusState private var typing: Bool

    private var away: Bool { newest.isAway || typing }
    private var folded: Bool { away && !callReopened && model.call == .running }

    var body: some View {
        // Its `scrollTo` goes once. A `ScrollPosition` would keep its target and go there again when
        // the keyboard opens.
        ScrollViewReader { place in
            list(place)
                .background(Color.papoContent)
                .overlay(alignment: .top) { Halo(edge: .top, strength: catchUp.above) }
                .overlay(alignment: .bottom) { Halo(edge: .bottom, strength: catchUp.below) }
                .overlay(alignment: .bottomTrailing) { shortcuts(place) }
        }
        // Room for the title row alone. A bar that grows moves the messages, so the topic and the
        // call lie over them.
        .safeAreaBar(edge: .top) {
            titleRow.hidden().padding(.bottom, 8)
        }
        .overlay(alignment: .top) {
            TopPill(folded: folded) { title }
        }
        .safeAreaBar(edge: .bottom) {
            Composer(channel: channel, draft: $draft, typing: $typing)
        }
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
            LazyVStack(alignment: .leading, spacing: 0) {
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
            switch phase {
            case .tracking, .interacting: goal = nil
            case .idle: finishTheWay(place)
            default: break
            }
            readShown()
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: newest.isAway) { readShown() }
        .onChange(of: away) {
            if !away { callReopened = false }
        }
    }

    private func glide(to message: Message.ID, _ place: ScrollViewProxy) {
        newest.leave()
        withAnimation(.smooth) { place.scrollTo(message, anchor: .top) }
    }

    /// The list only guesses where a message is that it has not laid out, and on iOS 26 it can stop
    /// half a screen short of it. From there it knows.
    private func finishTheWay(_ place: ScrollViewProxy) {
        guard let goal else { return }
        self.goal = nil
        if !shown.contains(goal) { glide(to: goal, place) }
    }

    private func openYouIfAsked() {
        guard opensYou else { return }
        opensYou = false
        model.open(.you)
    }

    /// Messages that only fly past on the way to another one are not read.
    private func readShown() {
        if !newest.isPassingBy { catchUp.saw(shown, in: Message.tonight.map(\.id)) }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow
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

    private var titleRow: some View {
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
    }

    private func shortcuts(_ place: ScrollViewProxy) -> some View {
        CatchUpButtons(catchUp: catchUp, atNewest: !newest.isAway) {
            guard let oldest = catchUp.skipped.first else { return }
            goal = oldest
            glide(to: oldest, place)
        } goToNewest: {
            goal = nil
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
