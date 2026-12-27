//! The sheet on which the cards of a message are written: as they will look, one under the other, with a
//! page for each of them. Nothing of it counts before it is applied.

import PapoFFI
import PapoModel
import SwiftUI

struct CardsEditor: View {
    let account: OpenAccount
    /// Those of the message, for the pictures of the cards.
    let files: CardFiles
    /// Whether the message may be left without any card.
    let canBeEmptied: Bool
    /// Gets the cards as they are now and as they were when the sheet opened. It closes unless this throws.
    let apply: ([WrittenCard], _ before: [WrittenCard]) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    /// What the cards were when it opened. Whoever presents it may read them anew meanwhile.
    @State private var original: [WrittenCard]
    @State private var written: [WrittenCard]
    /// The card whose page is open, if any.
    @State private var path: [WrittenCard.ID]
    /// Not while somebody is still in the middle of an address.
    @State private var tellsIssues: Bool
    /// Counts how often applying was refused, so that each time leads to the reason.
    @State private var refusals = 0
    @State private var isApplying = false
    @State private var failure: String?
    @State private var isAsking = false
    @State private var isDiscarded = false

    init(
        cards: [WrittenCard], account: OpenAccount, files: CardFiles = CardFiles(),
        canBeEmptied: Bool = true,
        apply: @escaping ([WrittenCard], _ before: [WrittenCard]) async throws -> Void
    ) {
        self.account = account
        self.files = files
        self.canBeEmptied = canBeEmptied
        self.apply = apply
        let first = cards.isEmpty ? [WrittenCard()] : cards
        _original = State(initialValue: cards)
        _written = State(initialValue: first)
        // With several, the person says which one.
        _path = State(initialValue: first.count == 1 ? first.map(\.id) : [])
        _tellsIssues = State(initialValue: !cards.issues(files: files.all).isEmpty)
    }

    var body: some View {
        NavigationStack(path: $path) {
            CardList(
                cards: $written, account: account, files: files,
                issues: shownIssues, issuesOf: { shownIssues.about($0, in: kept) }, add: add
            )
            .navigationTitle("Custom embeds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { PanelCloseButton(close: close) }
                ToolbarItem(placement: .confirmationAction) { applyButton }
            }
            .navigationDestination(for: WrittenCard.ID.self) { id in
                CardForm(
                    card: card(id), account: account, files: files,
                    issues: shownIssues.about(id, in: kept), refusals: refusals
                ) { remove(id) }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { applyButton }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let failure { FailureLine(words: failure) }
        }
        .disabled(isApplying)
        .interactiveDismissDisabled(isChanged)
        // The question has to be gone before this can close.
        .sheet(isPresented: $isAsking, onDismiss: closeIfDiscarded) {
            Confirmation(
                question: String(localized: "Discard embed changes?"),
                detail: String(localized: "What you changed here will be lost."),
                action: "Discard"
            ) { isDiscarded = true }
        }
    }

    /// Without those in which nothing was written.
    private var kept: [WrittenCard] { written.filter { !$0.isBlank } }

    private var isChanged: Bool { kept != original }

    private var issues: [FfiEmbedInputIssue] { kept.issues(files: files.all) }

    private var shownIssues: [FfiEmbedInputIssue] { tellsIssues ? issues : [] }

    private var applyButton: some View {
        Button("Apply", role: .confirm, action: finish)
            .disabled(!isChanged || (kept.isEmpty && !canBeEmptied))
            .accessibilityIdentifier("apply-cards")
    }

    /// Stands for a card that is gone while its page still closes.
    private func card(_ id: WrittenCard.ID) -> Binding<WrittenCard> {
        Binding(
            get: { written.first { $0.id == id } ?? WrittenCard() },
            set: { card in
                guard let index = written.firstIndex(where: { $0.id == id }) else { return }
                written[index] = card
            })
    }

    private func add() {
        let card = WrittenCard()
        written.append(card)
        path = [card.id]
    }

    private func remove(_ id: WrittenCard.ID) {
        path = []
        written.removeAll { $0.id == id }
    }

    private func close() {
        if isChanged { isAsking = true } else { dismiss() }
    }

    private func closeIfDiscarded() {
        if isDiscarded { dismiss() }
    }

    /// Goes to the first card that cannot be sent as it is, if there is one.
    private func finish() {
        if let issue = issues.first {
            tellsIssues = true
            refusals += 1
            path = issue.isAboutAll ? [] : [kept[Int(issue.embedIndex)].id]
            speak(issue.words)
            return
        }
        isApplying = true
        failure = nil
        Task {
            do {
                try await apply(kept, original)
                dismiss()
            } catch {
                let words =
                    error is CardsChangedMeanwhile
                    ? String(localized: "These embeds were changed somewhere else meanwhile.")
                    : String(localized: "Couldn’t save your edit.")
                failure = words
                speak(words)
            }
            isApplying = false
        }
    }
}

private struct FailureLine: View {
    let words: String

    var body: some View {
        Text(verbatim: words)
            .font(.subheadline)
            .foregroundStyle(Color.papoDangerText)
            .padding(12)
            .glassEffect(.regular, in: .capsule)
            .padding(.bottom, 8)
            .accessibilityIdentifier("cards-failure")
    }
}

/// The files of a message, and those among them that a card can show.
struct CardFiles {
    var all: [DraftAttachment] = []
    var pictures: [DraftAttachment] = []
}

extension CardFiles {
    init(of composer: Composer) {
        self.init(all: composer.draft.attachments, pictures: composer.filesForCards)
    }
}
