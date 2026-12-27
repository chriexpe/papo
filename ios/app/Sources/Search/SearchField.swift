//! The text field of a search, with Apple's search tokens for the filters that are settled. SwiftUI
//! has them only in a navigation bar. What the text means is `MessageSearch`'s to say: this tells it
//! what is written, and writes what it says.

import PapoModel
import SwiftUI

struct SearchField: View {
    let search: MessageSearch
    let account: OpenAccount
    /// In the empty field.
    let prompt: String

    var body: some View {
        // Read here: nothing else tells SwiftUI for sure that UIKit's field has to follow. Further out
        // it would draw what was found again with every letter.
        WrittenField(
            text: search.text, beginnings: search.beginnings, search: search, account: account,
            prompt: prompt, link: .papoLink)
    }
}

private struct WrittenField: UIViewRepresentable {
    let text: SearchText
    let beginnings: Int
    let search: MessageSearch
    let account: OpenAccount
    let prompt: String
    let link: Color

    func makeCoordinator() -> Coordinator { Coordinator(search: search) }

    func makeUIView(context: Context) -> FilterField {
        let field = FilterField()
        field.delegate = context.coordinator
        // Also when a token is deleted, which changes no text.
        let changed = UIAction { [coordinator = context.coordinator, weak field] _ in
            if let field { coordinator.tell(field) }
        }
        field.addAction(changed, for: .editingChanged)
        return field
    }

    func updateUIView(_ field: FilterField, context: Context) {
        field.placeholder = prompt
        // SwiftUI's tint does not reach it.
        field.tintColor = UIColor(link)
        field.tokenBackgroundColor = UIColor(link.opacity(0.24))
        field.show(text) { [account] filter in filter.words(in: account) }
        if context.coordinator.beginnings != beginnings {
            context.coordinator.beginnings = beginnings
            // SwiftUI looks at its views when the first responder changes. In the middle of an update
            // of them that never ends.
            Task { [weak field] in field?.becomeFirstResponder() }
        }
    }

    /// As wide as there is room. A long text would make it wider by itself.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: FilterField, context: Context)
        -> CGSize?
    {
        CGSize(
            width: proposal.replacingUnspecifiedDimensions().width,
            height: max(44, uiView.intrinsicContentSize.height))
    }

    /// Tells the search what the person does in the field. The field is not its own delegate: it asks
    /// that one what it does not know itself, and would never stop asking.
    final class Coordinator: NSObject, UITextFieldDelegate {
        private let search: MessageSearch
        /// As many as the field has taken the keyboard for.
        var beginnings: Int

        init(search: MessageSearch) {
            self.search = search
            beginnings = search.beginnings
        }

        func tell(_ field: UITextField) {
            let isComposing = field.markedTextRange != nil
            if search.isComposing != isComposing { search.isComposing = isComposing }
            guard let text = (field as? FilterField)?.written else { return }
            search.write(text)
        }

        func textFieldDidChangeSelection(_ textField: UITextField) { tell(textField) }

        /// The Search key takes what is offered, or ends the writing.
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            let isChoosing = search.offer != nil
            search.submit()
            if !isChoosing { textField.resignFirstResponder() }
            return false
        }

        /// The filters go with the words.
        func textFieldShouldClear(_ textField: UITextField) -> Bool {
            // The search may never have heard of what is still being put together, and would see
            // nothing to clear.
            (textField as? FilterField)?.clear()
            search.write(SearchText(typed: "", caret: 0))
            return false
        }
    }
}

final class FilterField: UISearchTextField {
    private var hasBegun = false
    /// While the text is set and not written.
    private var isBeingSet = false
    private var lastShown: SearchText?

    init() {
        super.init(frame: .zero)
        // The pill around it is its ground, and the button beside it says that this is a search.
        borderStyle = .none
        backgroundColor = .clear
        leftView = nil
        font = .preferredFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        allowsCopyingTokens = false
        clearButtonMode = .always
        returnKeyType = .search
        // Each of these would change what a filter means while it is typed.
        autocapitalizationType = .none
        autocorrectionType = .no
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        inlinePredictionType = .no
        accessibilityIdentifier = "search-field"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    /// Takes the keyboard as soon as it is there. Not again when its page comes back, which has
    /// something to read then.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !hasBegun else { return }
        hasBegun = true
        becomeFirstResponder()
    }

    /// Nil while that is not for the person to say: the text is being set, or is still being put
    /// together, as in Chinese or Japanese.
    var written: SearchText? {
        isBeingSet || markedTextRange != nil ? nil : shown
    }

    private var shown: SearchText {
        SearchText(
            filters: tokens.compactMap { $0.representedObject as? SettledFilter },
            typed: self.text(in: textualRange) ?? "", caret: caret)
    }

    /// Nil while it stands among the tokens, or something is selected.
    private var caret: Int? {
        guard let selected = selectedTextRange, selected.isEmpty else { return nil }
        let caret = offset(from: textualRange.start, to: selected.start)
        return caret >= 0 ? caret : nil
    }

    /// `words` says how a filter is shown. What is still being put together is left alone until there
    /// is something new to show: nobody is told of it, so that was chosen from a list.
    func show(_ text: SearchText, words: (SettledFilter) -> String) {
        guard markedTextRange == nil || text != lastShown else { return }
        lastShown = text
        let shown = shown
        guard text.filters != shown.filters || text.typed != shown.typed else { return }
        set(text, words: words)
    }

    func clear() {
        set(SearchText(typed: "", caret: 0)) { _ in "" }
    }

    private func set(_ text: SearchText, words: (SettledFilter) -> String) {
        isBeingSet = true
        defer { isBeingSet = false }
        unmarkText()
        self.text = text.typed
        // After the text, which takes their place.
        tokens = text.filters.map { filter in
            let token = UISearchToken(icon: nil, text: words(filter))
            token.representedObject = filter
            return token
        }
        guard let caret = text.caret,
            let place = position(from: textualRange.start, offset: caret)
        else { return }
        selectedTextRange = textRange(from: place, to: place)
    }
}
