//! The place in a card where a provider's player is: its web view, a sign that it loads, and a way to
//! try again when it did not.

import SwiftUI

/// What lies behind it shows until the page draws something.
struct ProviderScreen: View {
    let provider: ProviderPlayer
    let retry: () -> Void

    var body: some View {
        if provider.hasFailed {
            PictureNote(
                icon: "image-off", words: "Couldn’t load the player.", button: "Retry",
                action: retry
            )
            .background(Color.papoTile)
        } else {
            WebRoom(provider: provider)
                .overlay {
                    if !provider.hasArrived {
                        ProgressView()
                            .tint(.white)
                            .frame(width: 48, height: 48)
                            .background(.black.opacity(0.6), in: .circle)
                            .allowsHitTesting(false)
                    }
                }
        }
    }
}

/// Takes the web view in while it is on the screen.
private struct WebRoom: UIViewRepresentable {
    let provider: ProviderPlayer

    func makeUIView(context: Context) -> Host { Host(provider) }

    func updateUIView(_ host: Host, context: Context) {}

    final class Host: UIView {
        private let provider: ProviderPlayer

        init(_ provider: ProviderPlayer) {
            self.provider = provider
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not made from a nib") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { provider.hide(from: self) } else { provider.show(in: self) }
        }
    }
}
