//! A server's own emoji: how many there are, finding one, adding one, and deleting one from the grid.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerEmojiPage: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var saving = ChangeSaving<EmojiChange>()
    @State private var picking = PicturePicking()
    @State private var motion = EmojiMotion()
    @State private var query = ""
    @State private var panel: Panel?
    @FocusState private var isSearching: Bool

    private enum Panel: Identifiable {
        case name(PictureEditing.Opened)
        case delete(FfiCustomEmoji)

        var id: String {
            switch self {
            case .name: "name"
            case .delete(let emoji): emoji.id
            }
        }
    }

    var body: some View {
        SettingsPage(name: ManagingPage.emoji.name) {
            Section {
                if account.emojis.isFull {
                    Text("This server has all \(CustomEmojis.most) emoji that it can have.")
                        .foregroundStyle(Color.papoMuted)
                        .settingsRow()
                } else {
                    add
                }
            } footer: {
                Text(
                    "A name can’t be changed. To give an emoji another one, delete it and add it again."
                )
            }
            if !account.emojis.all.isEmpty {
                Section { search }
            }
            Section {
                emoji
            } header: {
                if !account.emojis.all.isEmpty {
                    Text("Emoji: \(account.emojis.all.count)")
                        .accessibilityIdentifier("server-emoji-count")
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .onScrollPhaseChange { _, phase in motion.follow(isScrolling: phase.isScrolling) }
        .refreshable { await account.emojiManagement.readAgain() }
        // The server tells nobody of an emoji that was deleted.
        .task(id: account.facts.connection == .online) {
            await account.emojiManagement.readAgain()
        }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .picksPictures(with: picking, for: account)
        .sheet(item: $panel) { panel in view(panel) }
    }

    @ViewBuilder private func view(_ panel: Panel) -> some View {
        switch panel {
        case .name(let picture):
            EmojiNamePanel(picture: picture, emojis: account.emojis) { name in
                save(.add(picture.file, picture.staysWhole ? nil : picture.crop, name: name))
            }
        case .delete(let emoji):
            Confirmation(
                question: String(localized: "Delete :\(emoji.name):?"),
                detail: String(
                    localized:
                        "It leaves the server’s emoji. Messages that have it may no longer show it."
                ),
                action: "Delete"
            ) {
                save(.delete(id: emoji.id, name: emoji.name))
            } subject: {
                EmojiPicture(emojiId: emoji.id, side: 64, account: account)
                    .accessibilityHidden(true)
            }
        }
    }

    private func save(_ change: EmojiChange) { saving.save(change, of: account, in: model) }

    // MARK: - Adding

    private var add: some View {
        ChangeRow(
            part: .adding, saving: saving, account: account,
            // An answer that got lost says nothing about whether the server has it.
            isSettled: { account.emojis.problem(ofNew: $0.name) == .taken }
        ) {
            Menu {
                PictureSources(picking: picking, use: use)
            } label: {
                ChangeRowLabel(
                    name: String(localized: "Add emoji"),
                    line: String(localized: "A square picture, or a GIF that moves"), icon: "plus",
                    isChanging: account.emojiManagement.isChanging(.adding))
            }
            // The words of a menu's button are drawn as a link.
            .tint(.primary)
            .accessibilityIdentifier("add-emoji")
        }
        .disabled(account.emojiManagement.isChanging(.adding))
        .settingsRow()
    }

    private var use: PictureUse {
        PictureUse(
            name: String(localized: "New emoji"), shape: 1, cornerRadius: { _ in 0 },
            staysWhole: \.staysWholeAsEmoji, save: name)
    }

    private func name(_ picture: PictureEditing.Opened) {
        Task {
            // UIKit presents nothing while the page on which it was cut goes away.
            while UIViewController.coversPages { try? await Task.sleep(for: .milliseconds(50)) }
            panel = .name(picture)
        }
    }

    // MARK: - Those that there are

    private var search: some View {
        PickerSearchField(
            prompt: "Search emoji", query: $query, isFocused: $isSearching,
            identifier: "server-emoji-search"
        ) {}
        .bareRow()
    }

    @ViewBuilder private var emoji: some View {
        let found = account.emojis.listed(matching: query)
        if found.isEmpty {
            Group {
                if !account.emojis.isLoaded {
                    ProgressView().frame(maxWidth: .infinity)
                } else if account.emojis.all.isEmpty {
                    Text("This server hasn’t added emoji yet.")
                } else {
                    Text("No emoji match “\(query)”")
                }
            }
            .foregroundStyle(Color.papoMuted)
            .settingsRow()
        } else {
            ServerEmojiRows(emoji: found, account: account, saving: saving, motion: motion) {
                panel = .delete($0)
            }
        }
    }
}
