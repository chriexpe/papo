//! A conversation under the top pill: the call is the pill's second row at the newest message, and
//! folds into the title row while the person reads older ones or types.

import SwiftUI

struct ConversationScreen: View {
    let channel: Channel

    @Environment(LookModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var place = ScrollTrial.current.opening
    @State private var hold = ListHold()
    @State private var oldestAsked: Message.ID?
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
        list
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

    private func row(_ message: Message) -> some View {
        MessageRow(
            message: message, openProfile: { people = .person(message.author) },
            delete: { deleting = message })
    }

    private var shortcuts: some View {
        CatchUpButtons(catchUp: catchUp, atNewest: !readingOlder) {
            guard let oldest = catchUp.skipped.first else { return }
            goToOldest(oldest)
        } goToNewest: {
            goToNewest()
        } clear: {
            catchUp.clear()
        }
        .padding(.trailing, 18)
        .padding(.bottom, 8)
    }
}

// The arrangements of the list, for the trial.
extension ConversationScreen {
    @ViewBuilder fileprivate var list: some View {
        switch ScrollTrial.current {
        case .offset, .prompt: offsetList
        case .clamp: clampList
        case .untargeted: untargetedList
        case .anchored: anchoredList
        case .control: controlList
        }
    }

    // MARK: offset

    private var offsetList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { rows }
                .scrollTargetLayout()
                .padding(.bottom, 8)
        }
        .scrollPosition($place)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .onScrollTargetVisibilityChange(idType: Message.ID.self, threshold: 0.6) { shown in
            self.shown = shown
            readShown()
        }
        .onScrollPhaseChange { _, phase, context in
            changed(to: phase, context.geometry)
            keepToEnd(context.geometry)
            readShown()
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, list in
            noteReading(list)
            keepToEnd(list)
        }
    }

    private func keepToEnd(_ list: ScrollGeometry) {
        guard list.containerSize.height > 0 else { return }
        hold.endY = list.endY
        guard hold.isMisplaced(past: list.past) else { return }
        if ScrollTrial.current == .prompt {
            place.scrollTo(y: list.endY)
        } else {
            // After this layout: a correction inside it can start the next one, without end.
            Task { place.scrollTo(y: hold.endY) }
        }
    }

    // MARK: clamp

    private var clampList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { rows }
                .scrollTargetLayout()
                .padding(.bottom, 8)
                .background { EndClamp(hold: hold) }
        }
        .scrollPosition($place)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .onScrollTargetVisibilityChange(idType: Message.ID.self, threshold: 0.6) { shown in
            self.shown = shown
            readShown()
        }
        .onScrollPhaseChange { _, phase, context in
            changed(to: phase, context.geometry)
            readShown()
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, list in
            noteReading(list)
            hold.endY = list.endY
        }
    }

    // MARK: untargeted

    private var untargetedList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { rowsThatReport }
                    .padding(.bottom, 8)
            }
            .scrollPosition($place)
            .defaultScrollAnchor(.bottom)
            .onScrollPhaseChange { _, phase, context in
                changed(to: phase, context.geometry)
                readShown()
            }
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, list in
                noteReading(list)
            }
            .onChange(of: oldestAsked) { _, oldest in
                guard let oldest else { return }
                withAnimation(.smooth) { proxy.scrollTo(oldest, anchor: .top) }
                oldestAsked = nil
            }
        }
    }

    /// Without a target layout there is no list-wide report of the rows on screen.
    private var rowsThatReport: some View {
        ForEach(Message.tonight) { message in
            if message.id == Message.skipped.first { NewMessagesLine() }
            row(message)
                .onScrollVisibilityChange(threshold: 0.6) { visible in
                    shown.removeAll { $0 == message.id }
                    if visible { shown.append(message.id) }
                    readShown()
                }
                .onDisappear { shown.removeAll { $0 == message.id } }
        }
    }

    // MARK: anchored

    private var anchoredList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { rows }
                .scrollTargetLayout()
                .padding(.bottom, 8)
        }
        .scrollPosition($place)
        .defaultScrollAnchor(.bottom)
        .onScrollTargetVisibilityChange(idType: Message.ID.self, threshold: 0.6) { shown in
            self.shown = shown
            readShown()
        }
        .onScrollPhaseChange { _, phase, context in
            changed(to: phase, context.geometry)
            readShown()
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, list in
            noteReading(list)
            hold.endY = list.endY
        }
    }

    // MARK: control

    private var controlList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { rows }
                .scrollTargetLayout()
                .padding(.bottom, 8)
        }
        .scrollPosition($place)
        .defaultScrollAnchor(.bottom)
        .onScrollTargetVisibilityChange(idType: Message.ID.self, threshold: 0.6) { shown in
            self.shown = shown
            readShown()
        }
        .onScrollPhaseChange { _, phase in
            gliding = phase == .animating
            readShown()
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: Bool.self) { list in
            ListLog.note(list)
            return list.contentSize.height + list.contentInsets.bottom - list.visibleRect.maxY > 40
        } action: { _, older in
            readingOlder = older
        }
    }

    // MARK: shared

    private func changed(to phase: ScrollPhase, _ list: ScrollGeometry) {
        gliding = phase == .animating
        hold.changed(to: phase, list)
        if phase == .idle { readingOlder = !list.isAtEnd }
    }

    /// At rest the bars may change the geometry, and must not be changed by it in turn: the call
    /// folds while older messages are read, which moves the top bar's end.
    private func noteReading(_ list: ScrollGeometry) {
        ListLog.note(list)
        if hold.moving { readingOlder = !list.isAtEnd }
    }

    private var rows: some View {
        ForEach(Message.tonight) { message in
            if message.id == Message.skipped.first { NewMessagesLine() }
            row(message)
        }
    }

    fileprivate func goToOldest(_ oldest: Message.ID) {
        hold.follows = false
        if ScrollTrial.current == .untargeted {
            oldestAsked = oldest
        } else {
            withAnimation(.smooth) { place.scrollTo(id: oldest, anchor: .top) }
        }
    }

    fileprivate func goToNewest() {
        hold.returning = true
        switch ScrollTrial.current {
        case .offset, .prompt, .clamp, .anchored:
            withAnimation(.smooth) { place.scrollTo(y: hold.endY) }
        case .untargeted, .control:
            withAnimation(.smooth) { place.scrollTo(edge: .bottom) }
        }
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
