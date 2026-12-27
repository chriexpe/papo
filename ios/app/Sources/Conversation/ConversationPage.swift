//! One conversation: its messages, with the header over them, the composer below, and the light, the
//! buttons and the pills that lie on them. `ConversationVisit` knows what shows and where to go;
//! this lays it out.

import PapoFFI
import PapoModel
import SwiftUI

struct ConversationPage: View {
    private let account: OpenAccount
    private let channelId: String
    /// Nil once the session is closed, just before the page goes.
    private let composer: Composer?
    /// Whether the page was opened for one message, which nothing should lie over.
    private let isForMessage: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    @State private var visit: ConversationVisit
    @State private var allowances: MessageAllowances
    @State private var standing: DirectStanding
    /// The channel or person as last listed: they keep their name on screen after they are gone.
    @State private var subject: ConversationSubject?
    @State private var topicShown = false
    @State private var headerHeight = ConversationTitle.room
    /// Another page lies over this one, or something that took it out of the window.
    @State private var isOutOfSight = false
    /// Something was presented over the page.
    @State private var isObscured = false
    @State private var unconfirmed: UnconfirmedMessage?
    /// While the person decides whether to delete it.
    @State private var deleting: MessageRow?
    /// Whose cards are being written anew.
    @State private var cardsEdited: HeldMessage?
    @State private var reactions = ConversationReactions()
    @State private var cards = CardReader()
    @State private var pins: ConversationPins
    @State private var search: ConversationSearch
    /// The message that what is written is about.
    @State private var target: String?
    @State private var people: PeopleShown?
    @State private var isWriting = false
    @State private var panel = ComposerPanel()
    @State private var suggestions: Suggestions?
    @State private var suggestionsHeight: CGFloat = 0
    @State private var waysHeight: CGFloat = 0
    @State private var footHeight: CGFloat = 0

    init(
        account: OpenAccount, channelId: String, message: ConversationGoal?, opensAtNewest: Bool
    ) {
        self.account = account
        self.channelId = channelId
        isForMessage = message != nil
        composer = try? account.composers.composer(for: channelId)
        _visit = State(
            initialValue: ConversationVisit(
                session: account.session, channelId: channelId, at: message,
                opensAtNewest: opensAtNewest))
        _allowances = State(
            initialValue: MessageAllowances(session: account.session, channelId: channelId))
        _standing = State(initialValue: DirectStanding(of: account, channelId: channelId))
        _pins = State(initialValue: ConversationPins(of: account, channelId: channelId))
        _suggestions = State(initialValue: composer.map { Suggestions(for: $0, of: account) })
        _search = State(initialValue: ConversationSearch(of: account, channelId: channelId))
    }

    private var listed: ConversationSubject? {
        if let channel = account.channels.channels.first(where: { $0.id == channelId }) {
            return .channel(channel)
        }
        return model.direct[account.id, channelId].map(ConversationSubject.init)
    }

    /// Whether every channel and direct conversation of the account is known.
    private var isListComplete: Bool { account.channels.isLoaded && account.badges.isComplete }

    /// What keeps the two people of a direct conversation from writing to each other.
    private var barrier: DirectStanding.Barrier? { standing.barrier(with: subject?.person) }

    private var trouble: ConnectionTrouble? { account.facts.connection.trouble }

    private var content: ConversationContent {
        visit.content(during: trouble, isListed: listed != nil || !isListComplete)
    }

    var body: some View {
        layers(content)
            .overlay { TopFade(colour: .papoContent) }
            .overlay(alignment: .top) { Halo(edge: .top, strength: marks?.above ?? 0) }
            // Room for the title row alone. A bar that grows moves the messages, so what unfolds
            // under the title lies over them.
            .safeAreaBar(edge: .top, spacing: 0) {
                Color.clear.frame(height: ConversationTitle.room)
            }
            .shaded(by: search)
            .descriptionOnOpening(of: subject, isWanted: showsDescription, isShown: $topicShown)
            .overlay(alignment: .top) { header }
            .screenGround(.content)
            .talkButtonClears(footHeight + (isSuggesting ? suggestionsHeight : waysHeight))
            .askingToSendTwice($unconfirmed) { unsent.sendAgain($0, accepting: .mayDuplicate) }
            .messageDeletion($deleting, in: channelId, of: account)
            .editsCards(
                of: $cardsEdited, in: visit.stage?.window, channelId: channelId, account: account
            )
            .messageReactions(
                reactions, in: channelId, of: account, window: visit.stage?.window,
                actions: actions.reactions, talkingTo: listed?.person
            )
            .pinnedMessages(
                pins, in: subject, isGone: !content.canBeWrittenIn, of: account, actions: actions
            ) { message in
                go { visit.goToPinned(message) }
            }
            .peoplePanel($people)
            .readsCards(cards, of: account)
            .pageTask { await visit.stay() }
            .pageTask { await model.keepFollowing { try await allowances.follow() } }
            .pageTask(id: subject?.person) {
                await standing.follow(subject?.person, in: model.direct)
            }
            .onChange(of: listed, initial: true) {
                if let listed { subject = listed }
            }
            .onChange(of: listed == nil) { _, isGone in
                if !isGone { visit.listedAgain() }
            }
            // Told at once: SwiftUI may wait with what else follows until the page is back.
            .onAppear {
                isOutOfSight = false
                visit.isWatched = isWatched
            }
            .onDisappear {
                isOutOfSight = true
                visit.isWatched = false
            }
            .onChange(of: isWatched, initial: true) { visit.isWatched = isWatched }
            .onChange(of: visit.failedJourney) { tellFailedJourney() }
            .endsMedia(in: visit.stage?.window, isOpen: content.canBeWrittenIn)
            .onDisappear {
                Task { await composer?.saveNow() }
            }
    }

    /// Whether the reader can see messages arrive.
    private var isWatched: Bool {
        phase == .active && !isOutOfSight && !isObscured && !panel.isTall
            && !search.isOpen
    }

    private var showsDescription: Bool { model.settings.showsDescription && !isForMessage }

    // MARK: Layers

    private func layers(_ content: ConversationContent) -> some View {
        GeometryReader { page in
            let bars = page.safeAreaInsets
            VStack(spacing: 0) {
                notice(content)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 0) {
                            // A pin can be on its way before there are messages.
                            if content == .messages || visit.journey != nil, !panel.isTall,
                                !isSuggesting
                            {
                                ways
                            }
                        }
                        .onHeightChange { waysHeight = $0 }
                    }
                    .overlay(alignment: .bottom) {
                        if let composer, let suggestions {
                            SuggestionPanel(
                                suggestions: suggestions, composer: composer, account: account,
                                isWriting: isWriting && content.canBeWrittenIn
                            )
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.size.height
                            } action: { height in
                                suggestionsHeight = height
                            }
                        }
                    }
                    // Over the messages, which come with the composer, as does a tall panel.
                    .zIndex(panel.isTall ? 0 : 1)
                foot(content, on: page)
                    .onHeightChange { footHeight = $0 }
                    .background { Halo(edge: .bottom, strength: marks?.below ?? 0) }
                    .background {
                        if content == .messages { BottomFade(colour: .papoContent) }
                    }
                    .background {
                        if content == .messages {
                            messages(
                                titleEnd: bars.top,
                                screen: page.size.height + bars.top + bars.bottom)
                        }
                    }
            }
        }
    }

    @ViewBuilder private func notice(_ content: ConversationContent) -> some View {
        // When the two cannot write to each other, the bar in the field's place says so.
        let isBarred = barrier != nil
        if content == .messages || isBarred && (content == .empty || !content.canBeWrittenIn) {
            Color.clear.allowsHitTesting(false)
        } else {
            ConversationNotice(content: content, subject: subject) { visit.retry() }
                .contentShape(.rect)
                .onTapGesture(perform: panel.close)
        }
    }

    /// Also there when nothing can be written, because the messages hang on it.
    private func foot(_ content: ConversationContent, on page: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            if let person = subject?.person, let barrier {
                BlockedBar(
                    barrier: barrier, person: person, name: subject?.name ?? "", account: account)
            } else if let composer, content.canBeWrittenIn {
                ComposerBar(
                    composer: composer, account: account, prompt: subject?.prompt ?? "",
                    place: subject?.place ?? "",
                    typing: typing, typingMovesMessages: typingMovesMessages,
                    isWriting: $isWriting, target: $target, panel: panel
                ) {
                    ComposerSubject(
                        composer: composer, account: account, window: visit.stage?.window,
                        openOriginal: actions.openOriginal)
                } sent: {
                    visit.goToNewest()
                }
                .composerPanel(
                    panel, on: page, isWriting: $isWriting,
                    name: model.pickerName(for: composer, at: panel.part)
                ) {
                    ComposerPicker(
                        composer: composer, account: account, panel: panel, isSearching: $0,
                        sent: { visit.goToNewest() })
                }
            } else {
                Color.clear.frame(height: 1)
            }
        }
        // No least height here: with one, a foot that takes more than half the page is cut to that.
        .frame(maxWidth: .infinity)
    }

    /// Whether something is offered over the field, where the ways and who types are otherwise.
    private var isSuggesting: Bool { suggestions?.offered.isEmpty == false }

    /// Not during a jump, whose pill is in the same place, nor under a panel, which is there too.
    private var typing: TypingLine? {
        guard visit.journey == nil, !panel.isOpen, !isSuggesting else { return nil }
        return account.typing.line(
            in: channelId, among: account.people, nobody: String(localized: "Someone"))
    }

    /// Not under a reader who is somewhere else in the conversation. What takes the pill's place needs
    /// its room back in any case.
    private var typingMovesMessages: Bool { visit.isAtNewest || panel.isOpen || isSuggesting }

    private var marks: CatchUpMarks? { visit.stage?.window.catchUp }

    @ViewBuilder private func messages(titleEnd: CGFloat, screen: CGFloat) -> some View {
        if let stage = visit.stage, let image = stage.window.timeline.image {
            HungAbove(height: screen) { top, behind in
                list(
                    stage, image,
                    covered: MessageList.Covered(
                        top: titleEnd - top, bottom: behind,
                        unfolded: max(0, headerHeight - ConversationTitle.room),
                        offered: isSuggesting ? suggestionsHeight : 0))
            }
            .id(ObjectIdentifier(stage.window))
        }
    }

    private func list(
        _ stage: ConversationVisit.Stage, _ image: TimelineImage, covered: MessageList.Covered
    ) -> some View {
        MessageList(
            content: MessageList.Content(image: image, newLine: visit.newLine),
            opening: stage.opening, followsNewest: stage.window.isLive, move: visit.move,
            covered: covered, lit: visit.lit,
            // With a bar in the field's place nothing says what the light is for, or ends it.
            target: barrier == nil ? target : nil, isWatched: isWatched && !panel.isOpen,
            account: account, actions: actions,
            answers: MessageList.Answers(
                drew: { image, shown, atEnd, made in
                    visit.drew(image, shown, atEnd: atEnd, after: made, in: stage.window)
                },
                stands: { visit.stands(at: $0, after: $1, in: stage.window) },
                movedByHand: {
                    visit.movedByHand()
                    panel.close()
                },
                tapped: panel.close,
                obscured: { isObscured in
                    self.isObscured = isObscured
                    // At once: what the list draws next is under a sheet already.
                    if isObscured { visit.isWatched = false }
                },
                menu: { [account, actions] row in
                    UIMenu.message(row, of: account, actions: actions)
                }))
    }

    private var header: some View {
        ConversationHeader(
            account: account, subject: subject, search: search, actions: actions,
            topicShown: $topicShown, height: $headerHeight, isGone: !content.canBeWrittenIn,
            isAway: !visit.isAtNewest || isWriting,
            showPins: { pins.showPanel() }, showPeople: { showPeople() }, openHit: open,
            back: { dismiss() })
    }

    private var ways: some View {
        VStack(alignment: .trailing, spacing: 8) {
            let hasHourglass = model.settings.showsHourglass
            // At the newest message it only clears what the hourglass would lead back to.
            let wayDown = visit.wayDown == .clearsCatchUp && !hasHourglass ? nil : visit.wayDown
            CatchUpButtons(
                isBehind: visit.isBehind && hasHourglass, share: visit.skippedShare, marks: marks,
                wayDown: wayDown
            ) {
                go { visit.goToOldestSkipped() }
            } goDown: {
                go { visit.goDown() }
            }
            .padding(.trailing, 18)
            if let journey = visit.journey {
                JourneyPill(journey: journey) { visit.cancelJourney() }
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.bottom, 8)
        .animation(.smooth(duration: 0.25), value: visit.journey)
    }

    // MARK: Actions

    /// What the title unfolded would lie over the message that this goes to, as would a tall panel,
    /// also over the way there. A low one leaves the messages where they are.
    private func go(_ travel: () -> Void) {
        withAnimation(reducesMotion ? .smooth : .bouncy(duration: 0.45)) { topicShown = false }
        panel.resize(toTall: false)
        travel()
    }

    /// The search stays open under the page of another conversation, for the next hit.
    private func open(_ hit: SearchHit) {
        guard hit.channelId != channelId else {
            search.close()
            return go { visit.goToFound(hit.place) }
        }
        search.endWriting()
        model.navigation.open(
            .conversation(
                account: account.id, channelId: hit.channelId, message: .found(hit.place)))
    }

    private var unsent: UnsentMessages {
        UnsentMessages(account: account, outcomes: model.outcomes)
    }

    private var actions: MessageActions {
        ConversationActions(
            account: account, person: subject?.person, composer: composer, visit: visit,
            allowances: allowances, standing: standing, pins: pins, reactions: reactions,
            cards: cards, model: model,
            page: ConversationActions.Page(
                go: go, showPerson: showPeople, startWriting: startWriting,
                editCards: { cardsEdited = HeldMessage($0, in: visit.stage?.window) },
                delete: { deleting = $0 },
                sendTwice: { unconfirmed = $0 })
        ).ofMessages
    }

    /// Without somebody, everyone on the server.
    private func showPeople(_ person: String? = nil) {
        people = PeopleShown(account: account, person: person, talkingTo: listed?.person)
    }

    /// Gives the field the focus. `subject` is what is written about from now on. VoiceOver would not
    /// say it: the line that shows it comes beside the field, which may have the focus already.
    private func startWriting(saying subject: String?) {
        isWriting = true
        if let subject { speak(subject) }
    }

    private func tellFailedJourney() {
        guard let journey = visit.failedJourney else { return }
        visit.forgetFailedJourney()
        model.outcomes.report(journey.problem)
    }
}

extension ConversationContent {
    /// Messages wait in the outbox while there is no connection, but not for a place that is gone.
    fileprivate var canBeWrittenIn: Bool {
        if case .closed = self { false } else { true }
    }
}
