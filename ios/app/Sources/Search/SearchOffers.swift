//! The list under a search field: the filters there are, or what the one that is being typed can
//! mean. A tap writes it into the field.

import PapoFFI
import PapoModel
import SwiftUI

struct SearchOffers: View {
    let offer: SearchOffer
    let search: MessageSearch
    let account: OpenAccount
    /// Under a field that lies over something else, which should stay in sight. What does not fit
    /// scrolls.
    var limit: CGFloat = 216

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .which(let name, _, _) = offer {
                Text("Which \(name)?")
                    .font(.subheadline)
                    .foregroundStyle(Color.papoMuted)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("search-which")
            }
            AtMost(height: limit) {
                ViewThatFits(in: .vertical) {
                    rows
                    // The keyboard stays: what is chosen here is a part of what is written.
                    ScrollView { rows }.scrollDismissesKeyboard(.never)
                }
            }
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder private var rows: some View {
        VStack(spacing: 0) {
            switch offer {
            case .filters(let keywords):
                ForEach(keywords, id: \.self) { keyword in
                    FilterRow(keyword: keyword) { search.begin(keyword) }
                }
            case .values(let choices, let keyword), .which(_, let choices, let keyword):
                if keyword.isDate { calendarRow }
                ForEach(choices, id: \.self) { choice in
                    ChoiceRow(choice: choice, keyword: keyword, account: account) {
                        search.choose(choice)
                    }
                }
            }
        }
    }

    private var calendarRow: some View {
        OfferRow(name: String(localized: "Choose a day…")) {
            search.askForDay()
        } mark: {
            Image(decorative: "calendar").foregroundStyle(Color.papoMuted)
        } detail: {
            EmptyView()
        }
        .accessibilityIdentifier("search-calendar")
    }
}

private struct FilterRow: View {
    let keyword: FfiSearchKeyword
    let choose: () -> Void

    var body: some View {
        OfferRow(name: SearchLanguage.shown.spelling(of: keyword), choose: choose) {
            Image(decorative: keyword.icon).foregroundStyle(Color.papoMuted)
        } detail: {
            Text(keyword.hint)
        }
        .accessibilityIdentifier("search-filter")
    }
}

private struct ChoiceRow: View {
    let choice: SearchOffer.Choice
    let keyword: FfiSearchKeyword
    let account: OpenAccount
    let choose: () -> Void

    var body: some View {
        let name = choice.name ?? choice.value.words(in: account)
        OfferRow(name: name, choose: choose) {
            switch choice.value {
            case .person(let id):
                Tile(name: name, size: 32, picture: .userAvatar(user: id), account: account)
            case .channel, .date:
                Image(decorative: keyword.icon).foregroundStyle(Color.papoMuted)
            case .link:
                Image(decorative: "link").foregroundStyle(Color.papoMuted)
            case .file:
                Image(decorative: "file").foregroundStyle(Color.papoMuted)
            }
        } detail: {
            switch choice.value {
            case .person:
                if let username = choice.username { Text(verbatim: "@\(username)") }
            case .channel, .link, .file:
                EmptyView()
            case .date(let date):
                Text(verbatim: date.words)
            }
        }
        .accessibilityIdentifier("search-choice")
    }
}

private struct OfferRow<Mark: View, Detail: View>: View {
    let name: String
    let choose: () -> Void
    @ViewBuilder let mark: Mark
    @ViewBuilder let detail: Detail

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                mark.frame(width: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name).fontWeight(.medium)
                    detail.font(.caption).foregroundStyle(Color.papoMuted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
