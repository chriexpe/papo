//! The message that a message answers: what it says, on up to two lines. A tap goes there.

import PapoFFI
import PapoModel
import SwiftUI

struct ReplyBox: View {
    let reply: MessageRow.Reply
    let people: People
    /// Nil where it leads nowhere.
    let open: ((_ messageId: String) -> Void)?

    @ScaledMetric(relativeTo: .subheadline) private var iconSide: CGFloat = 16

    var body: some View {
        if let open, let id = reply.messageId, reply.canBeOpened {
            Button {
                open(id)
            } label: {
                box.contentShape(.rect.inset(by: -4))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open the original message: \(reply.original.words(among: people))")
            .accessibilityIdentifier("open-original")
        } else {
            box
        }
    }

    private var box: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(decorative: "reply").resizable().frame(width: iconSide, height: iconSide)
                .alignmentGuide(.firstTextBaseline) { $0.height * 0.8 }
            Text(verbatim: reply.original.words(among: people)).lineLimit(2)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(8)
        .background(Color.papoTile.opacity(0.6), in: .rect(cornerRadius: 8, style: .continuous))
    }
}

extension MessageRow.Reply.Original {
    func words(among people: People) -> String {
        switch self {
        case .known(_, _, let snippet): snippet.words(among: people) ?? Self.unknown
        case .deleted: String(localized: "Original message deleted")
        case .unknown: Self.unknown
        }
    }

    private static var unknown: String { String(localized: "Reply to an earlier message") }
}

extension MessageRow.Reply {
    fileprivate var canBeOpened: Bool {
        if case .deleted = original { false } else { true }
    }
}

extension FfiSnippet {
    /// Nil when there is nothing to say.
    func words(among people: People) -> String? {
        switch self {
        case .text(let parts):
            parts.words(
                people.names(of: parts.mentioned, nobody: String(localized: "@unknown")),
                spoiler: "▮▮▮")
        case .gif: String(localized: "GIF")
        case .image: String(localized: "Image")
        case .video: String(localized: "Video")
        case .audio: String(localized: "Audio")
        case .file(let name): name
        case .link(let title, let domain): title ?? domain
        case .empty: nil
        }
    }
}
