//! The page around the list: a plain title bar and a plain field, in the same kind of bars as the
//! app's, so that the list gets the same insets.

import SwiftUI
import UIKit

struct TrialScreen: View {
    @Environment(Trial.self) private var trial

    var body: some View {
        GeometryReader { page in
            let bars = page.safeAreaInsets
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                composer.background {
                    list(titleEnd: bars.top, height: page.size.height + bars.top + bars.bottom)
                }
            }
        }
        .safeAreaBar(edge: .top, spacing: 0) { title }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    /// The list hangs on the composer, `height` being the screen's: whatever moves the composer, the
    /// keyboard or a longer draft, takes the rows along in the same frames. UIKit is not told in time
    /// how far the keyboard has come, so a list that moves itself jumps ahead.
    ///
    /// It ends well below the composer's upper edge, behind it, and begins above the screen. So rows
    /// that a closing keyboard brings back are there already.
    private func list(titleEnd: CGFloat, height: CGFloat) -> some View {
        GeometryReader { composer in
            let top = composer.frame(in: .global).minY - height
            MessageList(
                trial: trial,
                covered: Covered(top: titleEnd - top, bottom: Self.behindComposer)
            )
            .frame(height: height + Self.behindComposer)
            .offset(y: -height)
        }
    }

    /// More than the tallest composer and the edge of the screen below it.
    private static let behindComposer: CGFloat = 240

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
