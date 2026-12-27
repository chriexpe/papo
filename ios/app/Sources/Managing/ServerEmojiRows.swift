//! The grid of a server's emoji, each a button that asks before it deletes. It is made of rows of a
//! list, so that only those on screen load their pictures.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerEmojiRows: View {
    let emoji: [FfiCustomEmoji]
    let account: OpenAccount
    let saving: ChangeSaving<EmojiChange>
    let motion: EmojiMotion
    let delete: (FfiCustomEmoji) -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ForEach(rows) { row in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 4) {
                    ForEach(row.emoji, id: \.id) { emoji in
                        ServerEmojiTile(emoji: emoji, account: account, motion: motion) {
                            delete(emoji)
                        }
                    }
                    // The last ones are as wide as those above them.
                    ForEach(row.emoji.count..<columns, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
                ForEach(row.emoji, id: \.id) { emoji in
                    ChangeFailure(part: .emoji(id: emoji.id), saving: saving, account: account)
                        .padding(.horizontal, 12)
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            .listRowSeparator(.hidden)
            .settingsRow()
        }
    }

    private var columns: Int { textSize.isAccessibilitySize ? 2 : 3 }

    private struct Row: Identifiable {
        let id: String
        let emoji: ArraySlice<FfiCustomEmoji>
    }

    private var rows: [Row] {
        stride(from: 0, to: emoji.count, by: columns).map { start in
            let row = emoji[start..<min(start + columns, emoji.count)]
            return Row(id: emoji[start].id, emoji: row)
        }
    }
}

private struct ServerEmojiTile: View {
    let emoji: FfiCustomEmoji
    let account: OpenAccount
    let motion: EmojiMotion
    let delete: () -> Void

    var body: some View {
        Button(action: delete) {
            VStack(spacing: 6) {
                MovingEmoji(emojiId: emoji.id, side: 44, account: account, motion: motion)
                Text(verbatim: ":\(emoji.name):")
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 6)
            .padding(.top, 18)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) { mark.padding(6) }
            .contentShape(.rect)
        }
        // Else the whole row of the list would press all of its buttons.
        .buttonStyle(.borderless)
        .disabled(isGoing)
        .accessibilityLabel("Delete :\(emoji.name):")
        .accessibilityValue(isGoing ? Text("Deleting…") : Text(verbatim: ""))
        .accessibilityIdentifier("server-emoji")
    }

    private var isGoing: Bool { account.emojiManagement.isChanging(.emoji(id: emoji.id)) }

    @ViewBuilder private var mark: some View {
        if isGoing {
            ProgressView().controlSize(.small)
        } else {
            Image("trash")
                .resizable()
                .frame(width: 16, height: 16)
                .foregroundStyle(Color.papoMuted)
        }
    }
}
