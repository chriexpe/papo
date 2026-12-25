//! The end of Activity's list: the servers that did not answer, and older notifications, which load
//! as soon as the reader gets here.

import PapoModel
import SwiftUI

/// Give it another identity whenever other rows show, so that it starts afresh at their end. A page
/// that brought none the filter wants does not lead to the next one by itself: there may be many.
struct OlderActivity: View {
    @Environment(AppModel.self) private var model
    @State private var hasLoaded = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.activity.incomplete) { account in
                UnansweredServer(
                    name: model.serverName(of: account.id) ?? "", isAsking: account.inbox.isReading
                ) {
                    Task { await account.inbox.retry() }
                }
            }
            if model.activity.hasMore {
                if hasLoaded {
                    Button {
                        hasLoaded = false
                    } label: {
                        Text("Load older notifications")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                } else {
                    ProgressView()
                        .accessibilityLabel("Loading notifications")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .task {
                            await model.activity.loadOlder()
                            hasLoaded = true
                        }
                }
            }
        }
        .padding(.vertical, 8)
    }
}

private struct UnansweredServer: View {
    let name: String
    let isAsking: Bool
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name).fontWeight(.medium).lineLimit(1)
                Text("Couldn’t load notifications")
                    .font(.subheadline)
                    .foregroundStyle(Color.papoMuted)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if isAsking {
                ProgressView().controlSize(.small).frame(width: 44, height: 44)
            } else {
                RetryButton(retry: retry)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 56)
    }
}
