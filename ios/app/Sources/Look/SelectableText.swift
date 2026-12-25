//! Text of which a person can select a part, with links that somebody opens for it. On iOS, SwiftUI's
//! own text can only be copied whole.

import SwiftUI

struct SelectableText: UIViewRepresentable {
    let words: AttributedString
    var link = Color.papoLink
    let open: (_ link: URL) -> Void

    func makeCoordinator() -> LinksInText { LinksInText() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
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
        context.coordinator.open = open
        view.linkTextAttributes = [.foregroundColor: UIColor(link)]
        let text = NSMutableAttributedString(attributedString: NSAttributedString(words))
        // Setting it again would end a selection.
        guard view.text != text.string else { return }
        text.addAttributes(
            [
                // Of the size that the person chose in Papo, which only the view knows.
                .font: UIFont.preferredFont(
                    forTextStyle: .body, compatibleWith: view.traitCollection),
                .foregroundColor: UIColor.label,
            ],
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

/// UIKit would open them by itself, and load the page to show it when a finger rests on one.
final class LinksInText: NSObject, UITextViewDelegate {
    fileprivate var open: (_ link: URL) -> Void = { _ in }

    func textView(
        _ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction
    ) -> UIAction? {
        guard case .link(let link) = textItem.content else { return defaultAction }
        return UIAction { [open] _ in open(link) }
    }

    func textView(
        _ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu
    ) -> UITextItem.MenuConfiguration? {
        nil
    }
}
