//! The panel "Reactions": who reacted to a message, for one of its emoji at a time. `Reactors` reads
//! them; this shows them, and lets the account join in or take its own reaction back.

import PapoFFI
import PapoModel
import SwiftUI

struct ReactorsPanel: View {
    /// As it is now, which may change while the panel shows.
    let row: MessageRow
    let account: OpenAccount
    let actions: ReactionActions

    @State private var reactors: Reactors

    /// Opens with the people who reacted with `emoji`.
    init(
        row: MessageRow, emoji: FfiReactionEmoji, account: OpenAccount, actions: ReactionActions
    ) {
        self.row = row
        self.account = account
        self.actions = actions
        _reactors = State(initialValue: Reactors(of: account, emoji: emoji))
    }

    var body: some View {
        Panel(title: "Reactions") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(reactors.people, id: \.userId) { person in
                        ReactorRow(person: person, account: account)
                    }
                    rest
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    chips
                    joining
                }
            }
        }
        // Again once there is a connection: nobody is saved here. Those who show stay without one.
        .task(id: Reading(reactions: row.reactions, isOnline: isOnline)) {
            guard isOnline || reactors.people.isEmpty else { return }
            await reactors.load(row)
        }
    }

    private struct Reading: Equatable {
        let reactions: [MessageRow.Reaction]
        let isOnline: Bool
    }

    private var isOnline: Bool { account.facts.connection == .online }

    private var chips: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(row.reactions, id: \.emoji) { reaction in chip(reaction) }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // The one that was held can be past the edge.
            .onAppear { reader.scrollTo(reactors.emoji) }
        }
    }

    private func chip(_ reaction: MessageRow.Reaction) -> some View {
        let isChosen = reaction.emoji == reactors.emoji
        return Button {
            Task { await reactors.choose(reaction.emoji) }
        } label: {
            ReactionLabel(reaction: reaction, isMarked: isChosen, account: account)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: reaction.spoken(for: account)))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("reactors-emoji")
    }

    /// Only where the account may.
    @ViewBuilder private var joining: some View {
        if let reaction = row.reactions.first(where: { $0.emoji == reactors.emoji }),
            actions.mayToggle(reaction)
        {
            PanelButton(title: reaction.isOwn ? "Remove my reaction" : "Add my reaction") {
                actions.toggle(reaction.emoji, row)
            }
            .disabled(account.ownReactions.isWaiting(reaction.emoji, on: row.id))
            .accessibilityIdentifier("reactors-own")
            .padding(.horizontal, 16)
        }
    }

    /// What stands for the people who are not here.
    @ViewBuilder private var rest: some View {
        if reactors.hasFailed {
            Text("Couldn’t load who reacted.")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .padding(.top, 14)
            PanelButton(title: "Retry loading reactions") {
                Task { await reactors.retry() }
            }
            .accessibilityIdentifier("reactors-retry")
        } else if reactors.isLoading {
            // Those who show stay while the reactions are read again.
            WhenSlow {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .accessibilityLabel("Loading who reacted")
            }
        } else if reactors.hasMore {
            PanelButton(title: "Load more people") {
                Task { await reactors.loadMore() }
            }
            .accessibilityIdentifier("reactors-more")
        }
    }
}

private struct ReactorRow: View {
    let person: FfiReactor
    let account: OpenAccount

    var body: some View {
        let name = account.people.name(of: person.userId) ?? String(localized: "Someone")
        let colour = account.people[person.userId]?.nameColour
        HStack(spacing: 12) {
            Tile(name: name, size: 36, picture: .userAvatar(user: person.userId), account: account)
            Text(verbatim: person.you ? String(localized: "You") : name)
                .fontWeight(.medium)
                .foregroundStyle(colour.map(Color.init(chosen:)) ?? .primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reactor")
    }
}

private struct PanelButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
    }
}
