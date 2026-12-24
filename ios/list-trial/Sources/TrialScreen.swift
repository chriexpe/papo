//! The page around the list: a plain title bar and a plain field, in the same kind of bars as the
//! app's, so that the list gets the same insets.

import SwiftUI
import UIKit

struct TrialScreen: View {
    @Environment(Trial.self) private var trial

    var body: some View {
        // UIKit does not reliably hear of SwiftUI's bars and keyboard, so they are read here.
        GeometryReader { page in
            let bars = page.safeAreaInsets
            InSteps(animatableData: bars.bottom) { bottom in
                MessageList(
                    trial: trial,
                    covered: Covered(top: bars.top, bottom: bars.bottom, bottomNow: bottom))
            }
            .ignoresSafeArea()
        }
        // Without spacing, a bar's edge is where the list's inset ends.
        .safeAreaBar(edge: .top, spacing: 0) { title }
        .safeAreaBar(edge: .bottom, spacing: 0) { composer }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private var title: some View {
        HStack(spacing: 16) {
            Text("Messages").font(.headline)
            Spacer()
            Button("Step") { trial.step() }
            Text(verbatim: "\(trial.judged)")
                .accessibilityIdentifier("judged")
                .accessibilityValue(trial.table)
        }
        .padding(.horizontal, 16)
        .frame(height: 62)
        .background { Marker { trial.probe.title = $0 } }
    }

    private var composer: some View {
        @Bindable var trial = trial
        return TextField("Message", text: $trial.draft, axis: .vertical)
            .lineLimit(1...6)
            .accessibilityIdentifier("message")
            .padding(13)
            .background(.quaternary, in: .rect(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background { Marker { trial.probe.composer = $0 } }
    }
}

/// While SwiftUI animates a number, this makes its content anew for each frame, with the number on
/// its way. It does that with the keyboard's height in the same frames in which it moves the
/// composer. Sending the list to the end in one UIKit animation would take away the rows that leave
/// the screen before they have left it.
private struct InSteps<Content: View>: View, nonisolated Animatable {
    nonisolated var animatableData: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View { content(animatableData) }
}

/// An empty view of the size of what it lies behind: the probe looks up where that is drawn.
private struct Marker: UIViewRepresentable {
    let made: (UIView) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        made(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
