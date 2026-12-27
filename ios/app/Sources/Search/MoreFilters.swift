//! The filters that a search with one can still take, in a row over what it found.

import PapoFFI
import PapoModel
import SwiftUI

struct MoreFilters: View {
    let search: MessageSearch

    var body: some View {
        let keywords = search.moreFilters
        if !keywords.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(keywords, id: \.self) { keyword in button(keyword) }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Add a filter")
        }
    }

    private func button(_ keyword: FfiSearchKeyword) -> some View {
        Button {
            search.begin(keyword)
        } label: {
            HStack(spacing: 6) {
                Image(decorative: keyword.icon).foregroundStyle(Color.papoMuted)
                Text(verbatim: SearchLanguage.shown.spelling(of: keyword)).fontWeight(.medium)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Color.papoField, in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(keyword.hint))
        .accessibilityIdentifier("search-more")
    }
}
