//! The panel "New message": a field that finds somebody by name, over the people of every account. A
//! tap opens the conversation with them, or one that was closed before.

import PapoFFI
import PapoModel
import SwiftUI

struct NewMessagePanel: View {
    let close: () -> Void

    @Environment(AppModel.self) private var model
    @State private var candidates: DirectCandidates
    @State private var opener = ConversationOpener()
    /// Whom the last tap was on, for another try.
    @State private var chosen: FfiDirectCandidate?
    @FocusState private var isSearching: Bool

    init(accounts: Accounts, open: OpenAccounts, close: @escaping () -> Void) {
        self.close = close
        _candidates = State(initialValue: DirectCandidates(accounts: accounts, open: open))
    }

    var body: some View {
        // Tall at once: the keyboard would leave half a panel no room for anybody.
        Panel(title: "New message", detents: [.large]) {
            VStack(alignment: .leading, spacing: 0) {
                field
                if let problem = opener.problem {
                    FeedbackLineView(line: problem, tryAgain: tryAgain)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { found }
                        .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .mask { fade }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
        }
        .task { await candidates.follow() }
        .onAppear { isSearching = true }
        .onDisappear { opener.cancel() }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(decorative: "search").foregroundStyle(Color.papoMuted)
            TextField("Find someone", text: $candidates.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isSearching)
                .accessibilityIdentifier("find-person")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .background(Color.papoTile.opacity(0.6), in: .capsule)
        .contentShape(.capsule)
        // The text itself is lower than a finger needs.
        .onTapGesture { isSearching = true }
    }

    /// The rows go under the field. iOS would cut them off at its edge.
    private var fade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
            Color.black.ignoresSafeArea(edges: .bottom)
        }
    }

    @ViewBuilder private var found: some View {
        switch candidates.content {
        case .loading:
            WhenSlow { ProgressView().frame(maxWidth: .infinity).padding(.top, 48) }
        case .nobody:
            Notice("No one found").padding(.top, 24)
        case .people(let people):
            SectionName(String(localized: "People"))
            ForEach(people, id: \.self) { person in
                CandidateRow(person: person, isOpening: opener.person == person.key) {
                    talk(to: person)
                }
                .blockRow(isFirst: person == people.first, isLast: person == people.last)
            }
        }
    }

    private func tryAgain() {
        if let chosen { talk(to: chosen) }
    }

    private func talk(to person: FfiDirectCandidate) {
        // It may have been signed out just now, and its people go with it.
        guard let account = model.open[person.account] else { return }
        chosen = person
        opener.open(with: person.userId, of: account, in: model, close: close)
    }
}

private struct CandidateRow: View {
    let person: FfiDirectCandidate
    let isOpening: Bool
    let open: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        let account = model.open[person.account]
        let colour = account?.people[person.userId]?.nameColour
        Button(action: open) {
            Row(
                name: person.name, line: line,
                colour: colour.map(Color.init(chosen:)) ?? .primary
            ) {
                Tile(
                    name: person.name, size: 36, picture: .userAvatar(user: person.userId),
                    account: account)
            } mark: {
                if isOpening { ProgressView() }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("candidate")
    }

    /// Whose server it is needs saying only when there is another one.
    private var line: String {
        let server = model.hasSeveralServers ? model.serverName(of: person.account) : nil
        return [person.username.map { "@\($0)" }, server].compactMap(\.self)
            .joined(separator: " · ")
    }
}

extension FfiDirectCandidate {
    fileprivate var key: ConversationOpener.Person {
        ConversationOpener.Person(account: account, userId: userId)
    }
}
