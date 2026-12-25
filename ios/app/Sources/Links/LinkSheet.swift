//! "Open this link?": the question before a link leads out of Papo, with all of its address, and the
//! way to trust its host from then on. What follows from the answer is the asker's.

import PapoModel
import SwiftUI

struct LinkQuestion: View {
    let page: OutsideLink
    let open: (_ isTrusted: Bool) -> Void
    var sheet = UIKitSheet(measured: { _ in }, close: {})

    @State private var isTrusted = false

    var body: some View {
        Confirmation(
            question: String(localized: "Open this link?"), detail: nil, action: "Open",
            sheet: sheet
        ) {
            open(isTrusted)
        } subject: {
            VStack(spacing: 12) {
                LinkAddress(page: page)
                Toggle(isOn: $isTrusted) {
                    Text("Always open links from \(page.host)").font(.subheadline)
                }
                .padding(.horizontal, 4)
                .accessibilityIdentifier("trust-host")
            }
            .multilineTextAlignment(.leading)
        }
        // The app's own, which only its pages have by themselves.
        .tint(.papoLink)
    }
}

/// The host stands out, because what is around it can be made to look like another one.
private struct LinkAddress: View {
    let page: OutsideLink

    var body: some View {
        AtMost(height: 160) {
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }
            }
        }
        .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityIdentifier("link-address")
    }

    private var words: some View {
        let parts = page.parts
        let host = Text(verbatim: parts.host).fontWeight(.semibold).foregroundStyle(.primary)
        return Text("\(Text(verbatim: parts.before))\(host)\(Text(verbatim: parts.after))")
            .font(.system(.footnote, design: .monospaced))
            .foregroundStyle(Color.papoMuted)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// UIKit presents it, over whatever lies on top of all: a link can be in a row of the list, in a menu,
/// in a panel or in a page that no view of SwiftUI's knows.
final class LinkSheet: UIHostingController<LinkQuestion> {
    /// The question that waits for its turn.
    private static var asking: Task<Void, Never>?

    /// Until it was laid out once.
    private var height: CGFloat = 240

    static func ask(about page: OutsideLink, open: @escaping (_ isTrusted: Bool) -> Void) {
        asking?.cancel()
        asking = Task {
            // UIKit refuses it while something else comes in or goes away, as the menu does in which
            // the link was.
            while UIViewController.onTop == nil {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            // A second tap on the link came before the sheet.
            guard let top = UIViewController.onTop, !(top is LinkSheet) else { return }
            top.present(LinkSheet(rootView: LinkQuestion(page: page, open: open)), animated: true)
        }
    }

    override init(rootView: LinkQuestion) {
        super.init(rootView: rootView)
        self.rootView.sheet = UIKitSheet(
            measured: { [weak self] height in self?.fit(height) },
            close: { [weak self] in self?.dismiss(animated: true) })
        sheetPresentationController?.detents = [
            .custom { [weak self] room in
                self.map { min($0.height, room.maximumDetentValue) }
            }
        ]
        sheetPresentationController?.prefersGrabberVisible = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Otherwise the sheet would not be of glass, as the others are.
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    private func fit(_ height: CGFloat) {
        guard height != self.height else { return }
        self.height = height
        sheetPresentationController?.animateChanges {
            sheetPresentationController?.invalidateDetents()
        }
    }
}
