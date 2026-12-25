//! The text field of a search, with Apple's search tokens for the filters that are settled. SwiftUI
//! has them only in a navigation bar. What the text means is `MessageSearch`'s to say: this tells it
//! what is written, and writes what it says.

import PapoModel
import SwiftUI

struct SearchField: UIViewRepresentable {
    let search: MessageSearch
    let account: OpenAccount
    /// In the empty field.
    let prompt: String

    func makeUIView(context: Context) -> FilterField {
        let field = FilterField()
        field.wrote = { [search] text in search.write(text) }
        field.submitted = { [search] in
            let isChoosing = search.offer != nil
            search.submit()
            return !isChoosing
        }
        return field
    }

    func updateUIView(_ field: FilterField, context: Context) {
        field.placeholder = prompt
        field.show(search.text) { [account] filter in filter.words(in: account) }
    }

    /// As wide as there is room. A long text would make it wider by itself.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: FilterField, context: Context)
        -> CGSize?
    {
        CGSize(
            width: proposal.replacingUnspecifiedDimensions().width,
            height: max(44, uiView.intrinsicContentSize.height))
    }
}

final class FilterField: UISearchTextField, UITextFieldDelegate {
    /// The person wrote this, or moved the caret.
    var wrote: ((SearchText) -> Void)?
    /// The person pressed the keyboard's Search key. Says whether that ends the writing.
    var submitted: (() -> Bool)?

    private var hasBegun = false
    /// While the text is set and not written.
    private var isBeingSet = false

    init() {
        super.init(frame: .zero)
        // The pill around it is its ground, and the button beside it says that this is a search.
        borderStyle = .none
        backgroundColor = .clear
        leftView = nil
        font = .preferredFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        tokenBackgroundColor = UIColor(Color.papoLink.opacity(0.24))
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
        delegate = self
        // Also when a token is deleted, which changes no text.
        addAction(UIAction { [weak self] _ in self?.tell() }, for: .editingChanged)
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

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if submitted?() == true { resignFirstResponder() }
        return false
    }

    /// The filters go with the words.
    func textFieldShouldClear(_ textField: UITextField) -> Bool {
        wrote?(SearchText(filters: [], typed: "", caret: 0))
        return false
    }

    func textFieldDidChangeSelection(_ textField: UITextField) { tell() }

    private func tell() {
        // What is marked is still being put together, as in Chinese or Japanese.
        guard !isBeingSet, markedTextRange == nil else { return }
        wrote?(written)
    }

    private var written: SearchText {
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

    /// `words` says how a filter is shown.
    func show(_ text: SearchText, words: (SettledFilter) -> String) {
        let written = written
        guard text.filters != written.filters || text.typed != written.typed else { return }
        isBeingSet = true
        defer { isBeingSet = false }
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
