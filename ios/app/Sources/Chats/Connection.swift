//! What Chats says while the server cannot be reached: over channels that are saved here, or in
//! their place when the server has not confirmed the account since the app started.

import PapoModel
import SwiftUI

/// Goes above the channels.
struct ConnectionBanner: View {
    let trouble: ConnectionTrouble
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            switch trouble {
            case .reconnecting:
                ProgressView().controlSize(.small)
                Text("Reconnecting…").accessibilityIdentifier("connection-banner")
                Spacer(minLength: 0)
            case .offline:
                Image(systemName: "wifi.slash").accessibilityHidden(true)
                Text("Offline · saved messages are available")
                    .accessibilityIdentifier("connection-banner")
                Spacer(minLength: 0)
                RetryButton(retry: retry)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.papoMuted)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
    }
}

/// Stands where the channels will be.
struct Reconnecting: View {
    let retry: () -> Void

    var body: some View {
        WhenSlow {
            VStack(spacing: 12) {
                ProgressView()
                Text("Reconnecting…").foregroundStyle(Color.papoMuted)
                RetryButton(retry: retry)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        }
    }
}

struct RetryButton: View {
    let retry: () -> Void

    var body: some View {
        Button(action: retry) {
            Text("Retry")
                .fontWeight(.semibold)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        // Otherwise all of the row that it stands in would do what it does.
        .buttonStyle(.borderless)
        .foregroundStyle(.tint)
        .accessibilityIdentifier("reconnect")
    }
}
