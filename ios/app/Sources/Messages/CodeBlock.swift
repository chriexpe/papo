//! A block of code with its language and a button that copies it. Long lines wrap: a box that
//! scrolls sideways would take the swipe that leads back.

import SwiftUI

struct CodeBlock: View {
    let language: String?
    let code: String

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(verbatim: language ?? "")
                    .font(.caption)
                    .foregroundStyle(Color.papoMuted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                IconButton("copy", "Copy code", action: copy)
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityIdentifier("copy-code")
            }
            .padding(.leading, 12)
            Text(verbatim: code)
                .font(.system(.subheadline, design: .monospaced))
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.papoTile, in: .rect(cornerRadius: 12, style: .continuous))
        .padding(.vertical, 2)
    }

    private func copy() {
        UIPasteboard.general.string = code
        model.outcomes.confirm(String(localized: "Copied"))
    }
}
