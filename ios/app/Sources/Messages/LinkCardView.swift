//! The card of a link in its row. A tap on it opens the page, a tap on a picture shows the picture, and
//! "Read more" opens what had no room. What is on the card, and where, is the model's to say.

import PapoFFI
import PapoModel
import SwiftUI

struct LinkCardView: View {
    let preview: LinkPreview
    let card: LinkCard
    let account: OpenAccount
    let reader: CardReader?

    @Environment(AppModel.self) private var model
    @Environment(\.playsMedia) private var playsMedia
    @ScaledMetric(relativeTo: .subheadline) private var narrowestWords: CGFloat = 120

    var body: some View {
        CardLayout(card: card, narrowestWords: narrowestWords, opensMore: reader != nil) {
            ForEach(card.parts, id: \.self) { part in
                pieces(of: part)
            }
        }
        // Behind the words, which let a tap through, and not around them: a button cannot hold the
        // others.
        .background {
            if let page = preview.page { pageButton(page) }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(card.colour.map(Color.init(chosenMark:)) ?? .papoMuted.opacity(0.6))
                .frame(width: 2)
        }
        .padding(.vertical, 2)
    }

    private func pageButton(_ page: URL) -> some View {
        Button {
            model.openLink(page, of: account.id)
        } label: {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(page))
        .accessibilityValue(Text(verbatim: card.media?.spokenLength ?? ""))
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("link-preview")
    }

    private func spoken(_ page: URL) -> Text {
        let site = card.site.name ?? page.host() ?? ""
        return if let title = card.spokenTitle {
            Text("Link preview, \(site): \(title)")
        } else {
            Text("Link preview, \(site)")
        }
    }

    // MARK: - Parts

    /// The part itself, and the copies of it that are only measured.
    @ViewBuilder private func pieces(of part: LinkCard.Part) -> some View {
        switch part {
        case .head:
            CardHead(card: card, account: account).words(.head, isSpoken: preview.page == nil)
        case .title:
            title(lines: 3).words(.title, isSpoken: preview.page == nil)
            title(lines: 2).measured(.shortTitle)
        case .byline:
            CardNote(words: card.byline ?? "").words(.byline)
        case .text:
            text(lines: card.textLines).words(.text)
            text(lines: card.textLines + 1).measured(.withMore(.text))
        case .fields:
            CardFields(fields: card.fields, lines: 2).words(.fields)
            CardFields(fields: card.fields, lines: 3).measured(.withMore(.fields))
        case .quote:
            quote(lines: card.quoteLines).words(.quote)
            quote(lines: card.quoteLines + 1).measured(.withMore(.quote))
        case .more:
            more.piece(.more)
        case .media:
            CardMediaView(
                card: card, previewId: preview.id, page: preview.page, account: account
            )
            .piece(.media)
        case .published:
            if let moment = card.publishedAt { CardMoment(moment: moment).words(.published) }
        case .footer:
            CardNote(words: card.footer ?? "").words(.footer)
        case .address:
            if let address = card.address {
                CardAddressLine(address: address).words(.address, isSpoken: false)
            }
        }
    }

    private func title(lines: Int) -> some View {
        Text(verbatim: card.title ?? "")
            .font(card.kind.isHeadline ? .headline : .subheadline.weight(.semibold))
            .foregroundStyle(preview.page == nil ? .primary : Color.papoLink)
            .lineLimit(lines)
    }

    private func text(lines: Int) -> some View {
        Text(verbatim: card.text ?? "")
            .font(card.kind == .post ? .body : .subheadline)
            .foregroundStyle(card.kind == .post ? .primary : .secondary)
            .lineLimit(lines)
    }

    @ViewBuilder private func quote(lines: Int) -> some View {
        if let quote = card.quote { CardQuote(quote: quote, lines: lines) }
    }

    /// Is only there with the room that the layout gives it.
    private var more: some View {
        ViewThatFits(in: .vertical) {
            Group {
                if playsMedia {
                    ReadMoreButton(card: card) { reader?.open(preview) }
                } else {
                    // Nothing can be tapped there, but the message may have a menu that offers it.
                    Color.clear.frame(minHeight: 1, idealHeight: 1)
                }
            }
            .onAppear { reader?.tellCut(preview) }
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

extension View {
    /// Something to read, which lets taps through to what lies behind it. What the card's own name says
    /// is not spoken again.
    fileprivate func words(_ part: LinkCard.Part, isSpoken: Bool = true) -> some View {
        allowsHitTesting(false).accessibilityHidden(true, isEnabled: !isSpoken).piece(part)
    }
}

extension FfiCardKind {
    /// Whether the title is what the page is about, and not only its name.
    fileprivate var isHeadline: Bool { self == .communityPost || self == .article }
}

/// Lies over the cut text as well, which is easier to hit.
private struct ReadMoreButton: View {
    let card: LinkCard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Text("Read more").font(.subheadline.weight(.medium))
                Image(decorative: "chevron-right").resizable().frame(width: 16, height: 16)
            }
            .foregroundStyle(Color.papoLink)
            .frame(minHeight: 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .contentShape(.rect.inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("read-more")
    }

    private var spoken: Text {
        if case .author(let author) = card.head {
            Text("Read the whole post by \(author.name)")
        } else {
            Text("Read more")
        }
    }
}
