//! What stands where messages are not there: they are on their way, they are missing, or this
//! version cannot show them.

import PapoModel
import SwiftUI

struct LoadingRow: View {
    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity, minHeight: 52)
            .accessibilityLabel("Loading messages")
    }
}

/// Messages between two others that are not here yet. They load by themselves as the reader comes
/// near. Loading and failing are equally high, so that nothing moves when one turns into the other.
struct HistoryGapRow: View {
    let notice: HistoryProgress.GapNotice
    let retry: () -> Void

    var body: some View {
        switch notice {
        case .none:
            Color.clear.frame(height: 0).accessibilityHidden(true)
        case .loading:
            failure.hidden().overlay {
                ProgressView().accessibilityLabel("Loading messages")
            }
        case .failed:
            failure
        }
    }

    private var failure: some View {
        VStack(spacing: 0) {
            Text("Couldn’t load these messages")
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
