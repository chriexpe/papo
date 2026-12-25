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

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    @State private var visit: ConversationVisit
    @State private var allowances: MessageAllowances
    @State private var standing: DirectStanding
    /// The channel or person as last listed: they keep their name on screen after they are gone.
    @State private var subject: ConversationSubject?
    @State private var topicShown = false
    @State private var headerHeight = ConversationTitle.room
    /// Something was presented over the page.
    @State private var isObscured = false
    @State private var unconfirmed: UnconfirmedMessage?
    /// While the person decides whether to delete it.
    @State private var deleting: MessageRow?
    @State private var reactions = ConversationReactions()
    @State private var cards = CardReader()
    @State private var pins: ConversationPins
    @State private var search: ConversationSearch
    /// The message that what is written is about.
    @State private var target: String?
    @State private var people: PeopleShown?
    @FocusState private var isWriting: Bool
    @State private var panel = ComposerPanel()
    @State private var suggestions: Suggestions?

    init(account: OpenAccount, channelId: String, message: ConversationGoal?) {
        self.account = account
        self.channelId = channelId
        composer = try? account.composers.composer(for: channelId)
        _visit = State(
            initialValue: ConversationVisit(
                session: account.session, channelId: channelId, at: message))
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
            .overlay(alignment: .top) { header }
            .screenColour(.papoContent)
            .askingToSendTwice($unconfirmed) { sendAgain($0, accepting: .mayDuplicate) }
            .messageDeletion($deleting, in: channelId, of: account)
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
            .task { await visit.stay() }
            .task { await model.keepFollowing { try await allowances.follow() } }
            .task(id: subject?.person) { await standing.follow(subject?.person, in: model.direct) }
            .onChange(of: listed, initial: true) {
                if let listed { subject = listed }
            }
            .onChange(of: listed == nil) { _, isGone in
                if !isGone { visit.listedAgain() }
            }
            .onChange(of: isWatched, initial: true) { visit.isWatched = isWatched }
            .onChange(of: visit.failedJourney) { tellFailedJourney() }
            .onDisappear {
                model.closeMedia()
                Task { await composer?.saveNow() }
            }
    }

    /// Whether the reader can see messages arrive.
    private var isWatched: Bool {
        phase == .active && !isObscured && !panel.isTall && !search.isOpen
    }

    // MARK: Layers

    private func layers(_ content: ConversationContent) -> some View {
        GeometryReader { page in
            let bars = page.safeAreaInsets
            VStack(spacing: 0) {
                notice(content)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        // A pin can be on its way before there are messages.
                        if content == .messages || visit.journey != nil, !panel.isTall,
                            !isSuggesting
                        {
                            ways
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if let composer, let suggestions {
                            SuggestionPanel(
                                suggestions: suggestions, composer: composer, account: account,
                                isWriting: isWriting && content.canBeWrittenIn)
                        }
                    }
                    // Over the messages, which come with the composer, as does a tall panel.
                    .zIndex(panel.isTall ? 0 : 1)
                foot(content, on: page)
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
        let isBarred = standing.barrier(with: subject?.person) != nil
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
            if let person = subject?.person, let barrier = standing.barrier(with: person) {
                BlockedBar(
                    barrier: barrier, person: person, name: subject?.name ?? "", account: account)
            } else if let composer, content.canBeWrittenIn {
                ComposerBar(
                    composer: composer, prompt: subject?.prompt ?? "", typing: typing,
                    isWriting: $isWriting, target: $target, panel: panel
                ) {
                    ComposerSubject(
                        composer: composer, account: account, window: visit.stage?.window,
                        openOriginal: actions.openOriginal)
                } sent: {
                    visit.goToNewest()
                }
                .composerPanel(panel, on: page, isWriting: $isWriting, name: "Emoji") {
                    ComposerEmoji(
                        composer: composer, account: account, panel: panel, isSearching: $0)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 1)
    }

    /// Whether something is offered over the field, where the ways and who types are otherwise.
    private var isSuggesting: Bool { suggestions?.offered.isEmpty == false }

    /// Not during a jump, whose pill is in the same place, nor under a panel, which is there too.
    private var typing: TypingLine? {
        guard visit.journey == nil, !panel.isOpen, !isSuggesting else { return nil }
        return account.typing.line(
            in: channelId, among: account.people, nobody: String(localized: "Someone"))
    }

    private var marks: CatchUpMarks? { visit.stage?.window.catchUp }

    @ViewBuilder private func messages(titleEnd: CGFloat, screen: CGFloat) -> some View {
        if let stage = visit.stage, let image = stage.window.timeline.image {
            HungAbove(height: screen) { top, behind in
                list(
                    stage, image,
                    covered: MessageList.Covered(
                        top: titleEnd - top, bottom: behind,
                        unfolded: max(0, headerHeight - ConversationTitle.room)))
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
            covered: covered, lit: visit.lit, target: target, account: account,
            actions: actions,
            answers: MessageList.Answers(
                drew: { image, shown, atEnd in
                    visit.drew(image, shown, atEnd: atEnd, in: stage.window)
                },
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
            showPins: { pins.showPanel() }, showPeople: { showPeople() }, openHit: open,
            back: { dismiss() })
    }

    private var ways: some View {
        VStack(alignment: .trailing, spacing: 8) {
            CatchUpButtons(
                isBehind: visit.isBehind, share: visit.skippedShare, marks: marks,
                wayDown: visit.wayDown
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

    /// What the title unfolded would lie over the message that this goes to.
    private func go(_ travel: () -> Void) {
        withAnimation(reducesMotion ? .smooth : .bouncy(duration: 0.45)) { topicShown = false }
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

    private var actions: MessageActions {
        MessageActions(
            allowed: { [allowances, pins, standing, person = subject?.person] message in
                guard standing.barrier(with: person) == nil else { return nil }
                return allowances.actions(for: message, pinned: pins.messages.holds(message.id))
            },
            reply: { message in
                composer?.answer(message, notifying: account.replyDefault.notifiesAuthor)
                startWriting(saying: message.asOriginal?.wordsWhenAnswered(by: account))
            },
            edit: { message in
                composer?.startEditing(message)
                startWriting(saying: String(localized: "Editing message"))
            },
            openOriginal: { messageId in go { visit.goToOriginal(messageId) } },
            openPerson: showPeople,
            openLink: { url in
                openURL(url) { isOpened in
                    guard !isOpened else { return }
                    model.outcomes.report(String(localized: "Couldn’t open this link."))
                }
            },
            cards: cards,
            saveVideos: { videos in
                model.outcomes.confirm(String(localized: "Saving…"))
                PictureSaving().save(
                    videos.map(MessageMedia.file), of: account, outcomes: model.outcomes)
            },
            share: { model.sharing.share($0, of: account, outcomes: model.outcomes) },
            sendAgain: { operation in
                switch operation.resending {
                case .safe: sendAgain(operation.id, accepting: .safe)
                case .mayDuplicate: unconfirmed = UnconfirmedMessage(id: operation.id)
                // It went, or could not go any more, while its menu was open.
                case nil: break
                }
            },
            discard: { operation in discard(operation.id) },
            delete: { message in deleting = message },
            setPinned: { isPinned, message in
                pins.setPinned(isPinned, message, telling: model.outcomes)
            },
            reactions: reactions.actions(
                of: account, with: subject?.person, allowances: allowances, standing: standing,
                outcomes: model.outcomes),
            changeAgain: { operation in changeAgain(operation.id) },
            gapNotice: { [visit, account] gap in
                let isOnline = account.facts.connection == .online
                return visit.stage?.window.notice(at: gap, isOnline: isOnline) ?? .none
            },
            showsLoading: { [visit] direction in
                visit.stage?.window.showsLoading(direction) ?? true
            },
            retryGap: { gap in visit.stage?.window.retry(gap) })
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

    private func sendAgain(_ localId: String, accepting: FfiOperation.Resending) {
        model.outcomes.attempt(orReport: String(localized: "Could not queue message")) {
            try await account.session.sendAgain(localId: localId, accepting: accepting)
        }
    }

    private func discard(_ localId: String) {
        model.outcomes.attempt(orReport: String(localized: "Something went wrong.")) {
            try await account.session.discardUnsent(localId: localId)
        }
    }

    private func changeAgain(_ localId: String) {
        model.outcomes.attempt(orReport: String(localized: "Something went wrong.")) {
            try await account.session.changeAgain(localId: localId)
        }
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
