//! One entry of the audit log: what kind of thing it was, a sentence, and the time. The people and
//! channels in the sentence narrow the log to themselves.

import PapoFFI
import PapoModel
import SwiftUI

struct AuditEntryRow: View {
    let entry: AuditLog.Entry
    let names: AuditNames
    let narrow: (AuditLink) -> Void

    var body: some View {
        let sentence = AuditSentence(entry.event, names: names)
        HStack(alignment: .top, spacing: 12) {
            mark
            VStack(alignment: .leading, spacing: 2) {
                sentence.text
                    .tint(.papoLink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: entry.moment.formatted(date: .omitted, time: .shortened))
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
            }
        }
        .padding(.vertical, 4)
        .environment(
            \.openURL,
            OpenURLAction { url in
                guard let link = AuditLink(url) else { return .discarded }
                narrow(link)
                return .handled
            }
        )
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            ForEach(sentence.links, id: \.link) { found in
                Button("Show only \(found.name)") { narrow(found.link) }
            }
        }
        .accessibilityIdentifier("audit-entry")
    }

    private var mark: some View {
        Image(decorative: entry.event.removes ? "trash" : icon)
            .resizable()
            .frame(width: 18, height: 18)
            .foregroundStyle(entry.event.removes ? Color.papoDangerText : .papoMuted)
            .frame(width: 34, height: 34)
            .background(Color.papoTile, in: .circle)
    }

    private var icon: String {
        switch entry.event.family {
        case .messages: "chat"
        case .channels: "hash"
        case .roles: "shield"
        case .members: "user"
        case .server: "gear"
        case nil: "history"
        }
    }
}
