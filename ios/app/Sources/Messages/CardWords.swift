//! What a card says about its page: whose it is, a quoted post, named values, and where it leads. The
//! row and the panel behind "Read more" share them.

import PapoFFI
import PapoModel
import SwiftUI

/// Whose page it is. What there is no room for goes, the least important first.
struct CardHead: View {
    let card: LinkCard
    let account: OpenAccount

    var body: some View {
        switch card.head {
        case .author(let author):
            line(name: author.name, showsMark: true) {
                Tile(name: author.name, size: 22, picture: author.picture, account: account)
            }
        case .community(let name, _):
            line(name: name, showsMark: false) {
                SiteMark(site: card.site, side: 22, account: account).clipShape(.circle)
            }
        case .site, .article:
            HStack(spacing: 6) {
                if card.site.name != nil {
                    SiteMark(site: card.site, side: 14, account: account)
                }
                CardNote(
                    words: [card.site.name, card.head.detail].compactMap(\.self)
                        .joined(separator: " · "))
            }
        case .onPicture:
            EmptyView()
        }
    }

    /// `showsMark` is whether the site's own stands before its name at the end.
    private func line<Mark: View>(
        name: String, showsMark: Bool, @ViewBuilder mark: () -> Mark
    ) -> some View {
        let mark = mark()
        let words = Text(verbatim: name).font(.subheadline.weight(.semibold)).lineLimit(1)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                mark
                words
                if let detail = card.head.detail { CardNote(words: detail) }
                Spacer(minLength: 8)
                SiteName(site: card.site, showsMark: showsMark, account: account)
            }
            HStack(spacing: 6) {
                mark
                words
                Spacer(minLength: 8)
                SiteName(site: card.site, showsMark: showsMark, account: account)
            }
            HStack(spacing: 6) {
                mark
                words
            }
        }
    }
}

extension LinkCard.Head {
    /// What stands beside the name, of whomever that is.
    var detail: String? {
        switch self {
        case .author(let author): author.handle
        case .community(_, let author): author.map { String(localized: "by \($0)") }
        case .site(let author): author
        case .article(let minutes): minutes.map { String(localized: "\($0) min read") }
        case .onPicture: nil
        }
    }
}

private struct SiteName: View {
    let site: LinkCard.Site
    let showsMark: Bool
    let account: OpenAccount

    var body: some View {
        HStack(spacing: 4) {
            if showsMark { SiteMark(site: site, side: 14, account: account) }
            CardNote(words: site.name ?? site.host ?? "")
        }
    }
}

/// The site's icon, and until it is there the first letter of its name.
struct SiteMark: View {
    let site: LinkCard.Site
    let side: CGFloat
    let account: OpenAccount

    var body: some View {
        Tile(
            name: String((site.name ?? site.host ?? "").prefix(1)), size: side, picture: site.icon,
            account: account)
    }
}

/// Small print on one line.
struct CardNote: View {
    let words: String

    var body: some View {
        Text(verbatim: words).font(.caption).foregroundStyle(Color.papoMuted).lineLimit(1)
    }
}

/// When a post was written.
struct CardMoment: View {
    let moment: Date

    var body: some View {
        // Today becomes yesterday while the conversation is open.
        TimelineView(.everyMinute) { context in
            let day = DayLabel(of: moment, now: context.date).words
            CardNote(words: "\(moment.formatted(.messageTime)) · \(day)")
        }
    }
}

/// The post that a post quotes. `lines` limits its text; nil shows all of it.
struct CardQuote: View {
    let quote: LinkCard.Quote
    let lines: Int?

    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let author = quote.author {
                    Text(verbatim: author).font(.caption.weight(.semibold)).layoutPriority(1)
                }
                if let handle = quote.handle {
                    Text(verbatim: handle).font(.caption).foregroundStyle(Color.papoMuted)
                }
            }
            .lineLimit(1)
            if let text = quote.text {
                Text(verbatim: text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(lines)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.papoSidebar, in: shape)
        .overlay { shape.strokeBorder(Color.papoMuted.opacity(0.25), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// Named values, up to three beside each other. `lines` limits each value; nil shows all of it.
struct CardFields: View {
    let fields: [FfiCardField]
    let lines: Int?

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let columns = textSize.isAccessibilitySize ? 1 : min(max(fields.count, 1), 3)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(stride(from: 0, to: fields.count, by: columns)), id: \.self) { start in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(start..<start + columns, id: \.self) { index in
                        cell(fields.indices.contains(index) ? fields[index] : nil)
                    }
                }
            }
        }
    }

    /// An empty one keeps the width of those above it.
    private func cell(_ field: FfiCardField?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: field?.label ?? "")
                .font(.caption)
                .foregroundStyle(Color.papoMuted)
                // One less than the value has.
                .lineLimit(lines.map { $0 - 1 })
            Text(verbatim: field?.value ?? "").font(.subheadline).lineLimit(lines)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(true, isEnabled: field == nil)
    }
}

/// Where the link leads, which is no longer in the text. The host is never cut.
struct CardAddressLine: View {
    let address: FfiCardAddress

    @ScaledMetric(relativeTo: .caption) private var iconSide: CGFloat = 13

    var body: some View {
        HStack(spacing: 6) {
            Image(decorative: "link").resizable().frame(width: iconSide, height: iconSide)
            HStack(spacing: 0) {
                Text(verbatim: address.host).foregroundStyle(.secondary).layoutPriority(1)
                Text(verbatim: address.rest)
            }
        }
        .lineLimit(1)
        .font(.system(.caption, design: .monospaced))
        .foregroundStyle(Color.papoMuted)
        .frame(minHeight: 22)
    }
}
