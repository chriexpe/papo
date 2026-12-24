//! What stands where messages are not there: they are on their way, they are missing, or this
//! version cannot show them.

import SwiftUI

struct LoadingRow: View {
    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity, minHeight: 52)
            .accessibilityLabel("Loading messages")
    }
}

/// The row cannot tell a page that failed from one that nobody asked for yet, so it only says that
/// messages are missing.
struct HistoryGapRow: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("Some messages are missing here.")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .multilineTextAlignment(.center)
            Button(action: retry) {
                Text("Retry").font(.subheadline.weight(.semibold))
                    .frame(minWidth: 88, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityIdentifier("retry-gap")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }
}

struct UnknownRow: View {
    var body: some View {
        Text("This version of Papo can’t show this message.")
            .font(.subheadline)
            .foregroundStyle(Color.papoMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(16)
    }
}
