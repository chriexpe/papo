//! The panel behind "Read more": everything that the server has of a page, to read, to select and to
//! look at.

import PapoFFI
import PapoModel
import SwiftUI

struct CardPanel: View {
    let card: LinkCard
    let page: URL?
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        Panel(title: card.site.name.map { Text(verbatim: $0) } ?? Text("Link preview")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(card.parts, id: \.self) { part in section(part) }
                    if !card.hiddenFields.isEmpty {
                        CardFields(fields: card.hiddenFields, lines: nil)
                    }
                    notes
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .setsPanelHeight()
            .toolbar {
                ToolbarItem(placement: .principal) { heading }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Group { ways }.tint(.primary)
                }
            }
        }
    }

    private func open(_ link: URL) { model.openLink(link, of: account.id) }

    /// Whose page it is and where, in the place of the panel's title.
    private var heading: some View {
        HStack(spacing: 8) {
            if card.site.name != nil { SiteMark(site: card.site, side: 28, account: account) }
            VStack(alignment: .leading, spacing: 0) {
                if let name = card.site.name {
                    Text(verbatim: name).font(.subheadline.weight(.semibold))
                }
                if card.site.name == nil, card.site.host == nil {
                    Text("Link preview").font(.headline)
                }
                if let host = card.site.host {
                    Text(verbatim: host)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Color.papoMuted)
                        .truncationMode(.middle)
                }
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// What can be done with the page.
    @ViewBuilder private var ways: some View {
        if let text = card.copiedText {
            CopyButton(icon: "copy", label: "Copy text", done: "Text copied", words: text)
                .accessibilityIdentifier("copy-card-text")
        }
        if let page {
            CopyButton(
                icon: "link", label: "Copy link", done: "Link copied", words: page.absoluteString)
            Button {
                open(page)
            } label: {
                Image("external")
            }
            .accessibilityLabel("Open in browser")
        }
    }

    /// In the order of the card, without what only leads here or away.
    @ViewBuilder private func section(_ part: LinkCard.Part) -> some View {
        switch part {
        case .head: author
        case .title:
            Text(verbatim: card.title ?? "")
                .font(.title3.weight(.semibold))
                .textSelection(.enabled)
        case .byline: Text(verbatim: card.byline ?? "").foregroundStyle(Color.papoMuted)
        case .text: SelectableText(words: LinkCard.linked(card.text ?? ""), open: open)
        case .fields: CardFields(fields: card.fields, lines: nil)
        case .quote:
            if let quote = card.quote {
                CardQuote(quote: quote, lines: nil).textSelection(.enabled)
            }
        case .media: if !card.pictures.isEmpty { pictures }
        case .published:
            if let moment = card.publishedAt { CardMoment(moment: moment) }
        case .footer:
            Text(verbatim: card.footer ?? "").font(.caption).foregroundStyle(Color.papoMuted)
        case .more, .address: EmptyView()
        }
    }

    /// The site itself has its name over the panel.
    @ViewBuilder private var author: some View {
        switch card.head {
        case .author(let author):
            HStack(spacing: 8) {
                Tile(name: author.name, size: 32, picture: author.picture, account: account)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: author.name).font(.subheadline.weight(.semibold))
                    if let handle = author.handle {
                        Text(verbatim: handle).font(.caption).foregroundStyle(Color.papoMuted)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        case .community(let name, _):
            CardNote(words: [name, card.head.detail].compactMap(\.self).joined(separator: " · "))
        case .site, .article, .onPicture:
            if let detail = card.head.detail { CardNote(words: detail) }
        }
    }

    private var pictures: some View {
        let pictures = card.pictures.map(MessageMedia.page)
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(card.pictureGroups, id: \.lowerBound) { group in
                if group.count == 1 {
                    MessagePicture(pictures: pictures, index: group.lowerBound, account: account)
                } else {
                    AlbumView(pictures: pictures, part: group, account: account)
                }
            }
        }
    }

    @ViewBuilder private var notes: some View {
        VStack(alignment: .leading, spacing: 4) {
            if card.isShortened {
                Text("Preview shortened. Open the original to read the full text.")
            }
            if !card.pictures.isEmpty {
                Text("Server previews are limited to 1024 px by default.")
            }
        }
        .font(.caption)
        .foregroundStyle(Color.papoMuted)
    }
}

/// A button of the bar that says for a moment that it copied.
private struct CopyButton: View {
    let icon: String
    let label: LocalizedStringKey
    /// What VoiceOver says then.
    let done: LocalizedStringResource
    let words: String

    /// Another one each time, so that the moment begins again.
    @State private var copied: UUID?

    var body: some View {
        Button {
            UIPasteboard.general.string = words
            copied = UUID()
            speak(String(localized: done))
        } label: {
            Image(copied == nil ? icon : "check")
        }
        .accessibilityLabel(label)
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = nil }
        }
    }
}
