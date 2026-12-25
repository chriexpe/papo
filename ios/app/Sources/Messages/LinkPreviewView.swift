//! What a link in a message leads to: a card with a line at its side, or a picture alone. A tap
//! opens the page.

import PapoFFI
import PapoModel
import SwiftUI

struct LinkPreviewView: View {
    let preview: LinkPreview
    let account: OpenAccount

    @Environment(\.openURL) private var openURL

    var body: some View {
        if let page = preview.page {
            Button {
                openURL(page)
            } label: {
                content.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken(page))
            .accessibilityAddTraits(.isLink)
            .accessibilityIdentifier("link-preview")
        } else {
            content
        }
    }

    @ViewBuilder private var content: some View {
        if let card = preview.card {
            LinkCard(card: card, leads: preview.page != nil) { picture(card.morePictures) }
        } else {
            picture(0)
        }
    }

    @ViewBuilder private func picture(_ more: Int) -> some View {
        if let picture = preview.picture {
            PreviewPicture(picture: picture, more: more, account: account)
        }
    }

    private func spoken(_ page: URL) -> Text {
        let site = preview.card?.source.first ?? page.host() ?? ""
        return if let title = preview.card?.title {
            Text("Link preview, \(site): \(title)")
        } else {
            Text("Link preview, \(site)")
        }
    }
}

private struct LinkCard<Picture: View>: View {
    let card: LinkPreview.Card
    /// Whether a tap opens a page.
    let leads: Bool
    @ViewBuilder let picture: Picture

    @ScaledMetric(relativeTo: .caption) private var iconSide: CGFloat = 13

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !card.source.isEmpty {
                Text(verbatim: card.source.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.papoMuted)
                    .lineLimit(1)
            }
            if let title = card.title {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(leads ? Color.papoLink : .primary)
                    .lineLimit(card.textLines == nil ? nil : 3)
            }
            if let text = card.text {
                Text(verbatim: text).font(.subheadline).lineLimit(card.textLines)
            }
            if let quote = card.quote {
                Text(verbatim: quote)
                    .font(.subheadline)
                    .foregroundStyle(Color.papoMuted)
                    .lineLimit(card.quoteLines)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color.papoMuted.opacity(0.6)).frame(width: 2)
                    }
            }
            ForEach(Array(card.fields.enumerated()), id: \.offset) { _, field in
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: field.label).font(.caption.weight(.semibold))
                    Text(verbatim: field.value).font(.subheadline)
                }
            }
            picture
            if let footer = card.footer {
                Text(verbatim: footer).font(.caption).foregroundStyle(Color.papoMuted)
            }
            if let address = card.address { line(for: address) }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(card.colour.map(Color.init(chosenMark:)) ?? .papoMuted.opacity(0.6))
                .frame(width: 2)
        }
        .padding(.vertical, 2)
    }

    /// Where the link leads, which is no longer in the text.
    private func line(for address: String) -> some View {
        HStack(spacing: 6) {
            Image(decorative: "link").resizable().frame(width: iconSide, height: iconSide)
            Text(verbatim: address).lineLimit(1).truncationMode(.middle)
        }
        .font(.system(.caption, design: .monospaced))
        .foregroundStyle(Color.papoMuted)
    }
}

/// A page's picture. It has no Retry of its own: a tap on it opens the page.
private struct PreviewPicture: View {
    let picture: FfiCardPicture
    let more: Int
    let account: OpenAccount

    @Environment(\.displayScale) private var scale

    var body: some View {
        PictureRoom(size: picture.size) { box in
            LoadedPicture(
                requests: account.requests(
                    for: [picture.source], of: picture.size, in: box, scale: scale),
                account: account
            ) { phase in
                switch phase {
                case .loading: ProgressView()
                case .shown(let image): DrawnPicture(image: image, fit: box.fit)
                case .failed: Image(decorative: "image-off").foregroundStyle(Color.papoMuted)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if more > 0 {
                Text(verbatim: "+\(more)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.6), in: .rect(cornerRadius: 6, style: .continuous))
                    .padding(8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(picture.altText.map { Text(verbatim: $0) } ?? Text("Image"))
    }
}
