//! The field a message is written in: the words look as they will once they are sent, while the signs
//! for that stay in the text, and the server's emoji have their pictures. It is UIKit's text view:
//! SwiftUI's does not say whether an input method is in the middle of a word, whose text nothing may
//! touch then, and takes no pictures but those that come from the keyboard.

import PapoModel
import SwiftUI

struct MessageField: View {
    private let composer: Composer
    private let account: OpenAccount
    /// What it says while it is empty.
    private let hint: String
    @Binding private var isWriting: Bool
    /// What the return key does in place of breaking the line. Nil when it breaks it.
    private let returned: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var textSize
    @State private var editor = FieldEditor()
    private var squares = EmojiSquares()

    init(
        composer: Composer, account: OpenAccount, hint: String, isWriting: Binding<Bool>,
        returned: (() -> Void)?
    ) {
        self.composer = composer
        self.account = account
        self.hint = hint
        _isWriting = isWriting
        self.returned = returned
    }

    var body: some View {
        let fonts = WrittenFonts(textSize, in: Look.drawn.colours)
        let named = account.emojis.named(in: composer.text)
        let pictures = pictures(of: named, in: fonts)
        WritingRoom(
            editor: editor, composer: composer,
            // A name stays one until its picture is there.
            shown: ShownText(of: composer.text, drawing: named.filter { pictures[$0.id] != nil }),
            looks: FieldEditor.Looks(fonts: fonts, pictures: pictures), hint: hint,
            isWriting: $isWriting, returned: returned
        )
        .overlay(alignment: .leading) {
            if composer.text.text.isEmpty { placeholder }
        }
        .loading(
            Set(named.map(\.id)), into: squares, side: fonts.emojiBounds.height, for: account
        )
        .onChange(of: isWriting, initial: true) { editor.follow(isWriting: isWriting) }
        .onDisappear { isWriting = false }
    }

    private var placeholder: some View {
        Text(verbatim: hint)
            .lineLimit(1)
            // The system's grey is too faint on glass with messages under it.
            .foregroundStyle(Color.papoMuted)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func pictures(of named: [NamedEmoji], in fonts: WrittenFonts) -> [String: UIImage] {
        named.reduce(into: [:]) { pictures, emoji in
            guard pictures[emoji.id] == nil else { return }
            pictures[emoji.id] = squares.square(
                of: emoji.id, side: fonts.emojiBounds.height, for: account)
        }
    }
}

/// The text view, as high as its text up to a point.
private struct WritingRoom: UIViewRepresentable {
    let editor: FieldEditor
    let composer: Composer
    let shown: ShownText
    let looks: FieldEditor.Looks
    let hint: String
    @Binding var isWriting: Bool
    let returned: (() -> Void)?

    func makeUIView(context: Context) -> WritingView { editor.makeView() }

    func updateUIView(_ view: WritingView, context: Context) {
        view.accessibilityLabel = hint
        editor.returned = returned
        let finishing: UIReturnKeyType = composer.edit == nil ? .send : .done
        view.nameReturnKey(returned == nil ? .default : finishing)
        editor.show(shown, of: composer, in: looks, isWriting: $isWriting)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView view: WritingView, context: Context
    ) -> CGSize? {
        let width = proposal.width ?? view.bounds.width
        // The stack around it asks how narrow and how wide it could be, whatever its height.
        guard width.isFinite, width > 0 else {
            return CGSize(width: width, height: view.bounds.height)
        }
        return CGSize(
            width: width, height: view.height(inWidth: width, plainFont: looks.fonts.plain))
    }
}
