//! Text of which a person can select a part, with links that open. On iOS, SwiftUI's own text can only
//! be copied whole.

import SwiftUI

struct SelectableText: UIViewRepresentable {
    let words: AttributedString
    var link = Color.papoLink

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        // As high as its words, inside a page that scrolls.
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        view.linkTextAttributes = [.foregroundColor: UIColor(link)]
        let text = NSMutableAttributedString(attributedString: NSAttributedString(words))
        // Setting it again would end a selection.
        guard view.text != text.string else { return }
        text.addAttributes(
            [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label],
            range: NSRange(location: 0, length: text.length))
        view.attributedText = text
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView: UITextView, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            .height
        return CGSize(width: width, height: height)
    }
}
