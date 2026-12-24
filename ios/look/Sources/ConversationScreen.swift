//! A conversation under the top pill: the call is the pill's second row at the newest message, and
//! folds into the title row while the person reads older ones or types.

import SwiftUI

struct ConversationScreen: View {
    let channel: Channel

    @Environment(LookModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var place = ScrollPosition()
    @State private var newest = NewestMessage()
    @State private var catchUp = CatchUp(skipped: Message.skipped)
    @State private var draft = ""
    @State private var readingOlder = false
    @State private var callReopened = false
    @State private var topicShown = false
    @State private var people: PeoplePanel?
    @State private var opensYou = false
    @State private var pinsShown = false
    @State private var deleting: Message?
    /// The messages on screen, and whether the list is on its way to one the person asked for.
    @State private var shown: [Message.ID] = []
    @State private var gliding = false
    @FocusState private var typing: Bool

    private var away: Bool { readingOlder || typing }
    private var folded: Bool { away && !callReopened && model.call == .running }

    var body: some View {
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
            .padding(.bottom, 8)
        }
        .scrollPosition($place)
        // Without the role for size changes: `NewestMessage` answers those.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .onScrollTargetVisibilityChange(idType: Message.ID.self, threshold: 0.6) { shown in
            self.shown = shown
            readShown()
        }
        .onScrollPhaseChange { _, phase, context in
            gliding = phase == .animating
            newest.changed(to: phase, context.geometry)
            stayAtNewest(context.geometry)
            readShown()
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: ScrollGeometry.self) { list in
            list
        } action: { _, list in
            readingOlder = !list.isAtNewest
            stayAtNewest(list)
        }
        .onChange(of: away) {
            if !away { callReopened = false }
        }
        .background(Color.papoContent)
        .overlay(alignment: .top) { Halo(edge: .top, strength: catchUp.above) }
        .overlay(alignment: .bottom) { Halo(edge: .bottom, strength: catchUp.below) }
        .overlay(alignment: .bottomTrailing) { shortcuts }
        .safeAreaBar(edge: .top) {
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

    private func stayAtNewest(_ list: ScrollGeometry) {
        if let offset = newest.correction(list) { place.scrollTo(y: offset) }
    }

    private func openYouIfAsked() {
        guard opensYou else { return }
        opensYou = false
        model.open(.you)
    }

    /// Messages that only fly past on the way to another one are not read.
    private func readShown() {
        if !gliding { catchUp.saw(shown, in: Message.tonight.map(\.id)) }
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

    private var shortcuts: some View {
        CatchUpButtons(catchUp: catchUp, atNewest: !readingOlder) {
            guard let oldest = catchUp.skipped.first else { return }
            newest.leave()
            withAnimation(.smooth) { place.scrollTo(id: oldest, anchor: .top) }
        } goToNewest: {
            newest.comeBack()
            withAnimation(.smooth) { place.scrollTo(y: newest.offset) }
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
