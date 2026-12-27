//! The page on which one card is written, under the card as it will look.

import PapoFFI
import PapoModel
import SwiftUI

struct CardForm: View {
    @Binding var card: WrittenCard
    let account: OpenAccount
    let files: CardFiles
    /// Those of this card.
    let issues: [FfiEmbedInputIssue]
    /// Changes whenever the person is to be led to the first of them.
    let refusals: Int
    let remove: () -> Void

    @State private var showsAuthor: Bool
    @State private var showsMedia: Bool
    @State private var showsFields: Bool

    init(
        card: Binding<WrittenCard>, account: OpenAccount, files: CardFiles,
        issues: [FfiEmbedInputIssue], refusals: Int, remove: @escaping () -> Void
    ) {
        _card = card
        self.account = account
        self.files = files
        self.issues = issues
        self.refusals = refusals
        self.remove = remove
        // What is in use is not hidden.
        let now = card.wrappedValue
        _showsAuthor = State(initialValue: now.hasAuthorOrFooter)
        _showsMedia = State(initialValue: now.hasMedia)
        _showsFields = State(initialValue: !now.fields.isEmpty)
    }

    var body: some View {
        ScrollViewReader { page in
            List {
                Section {
                    CardPreview(card: card, account: account, files: files)
                        .accessibilityIdentifier("card-preview")
                        .settingsRow()
                } footer: {
                    ForEach(about(.embed), id: \.self) { CardIssueLine(issue: $0) }
                }
                Section {
                    CardTextRow("Title", text: $card.title, issues: about(.title))
                    CardTextRow(
                        "Description", text: $card.text, lines: 8, issues: about(.description))
                    CardTextRow(
                        "Link URL", text: $card.link, isAddress: true, issues: about(.link))
                    CardTextRow("Site name", text: $card.site, issues: about(.siteName))
                    ColourField(colour: card.colour, isChanging: false) { card.colour = $0 }
                        .settingsRow()
                }
                .id(Part.words)
                Section { author }.id(Part.author)
                Section { media }.id(Part.media)
                Section { CardFieldRows(card: $card, isOpen: $showsFields, issues: issues) }
                    .id(Part.fields)
                Section {
                    DangerRow(
                        name: String(localized: "Remove card"), isChanging: false, act: remove
                    )
                    .accessibilityIdentifier("remove-card")
                    .settingsRow()
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .screenGround(.sidebar)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: refusals, initial: true) { showWhatIsBroken(on: page) }
        }
    }

    private func about(_ part: FfiEmbedInputPart) -> [FfiEmbedInputIssue] {
        issues.filter { $0.part == part }
    }

    /// A group of rows on the page.
    private enum Part {
        case words, author, media, fields

        init(_ part: FfiEmbedInputPart) {
            self =
                switch part {
                case .author, .authorLink, .authorIcon, .footer: .author
                case .thumbnail, .image, .video: .media
                case .fields, .fieldName, .fieldValue: .fields
                default: .words
                }
        }
    }

    private func showWhatIsBroken(on page: ScrollViewProxy) {
        let parts = issues.map { Part($0.part) }
        if parts.contains(.author) { showsAuthor = true }
        if parts.contains(.media) { showsMedia = true }
        if parts.contains(.fields) { showsFields = true }
        if let first = parts.first { page.scrollTo(first, anchor: .top) }
    }

    private var author: some View {
        DisclosureGroup(isExpanded: $showsAuthor) {
            CardTextRow("Author name", text: $card.author, issues: about(.author))
            CardTextRow(
                "Author URL", text: $card.authorLink, isAddress: true, issues: about(.authorLink))
            CardTextRow(
                "Author icon URL (HTTPS)", text: $card.authorIcon, isAddress: true,
                issues: about(.authorIcon))
            CardTextRow("Footer", text: $card.footer, lines: 4, issues: about(.footer))
        } label: {
            Text("Author and footer").frame(minHeight: 44)
        }
        .settingsRow()
    }

    private var media: some View {
        DisclosureGroup(isExpanded: $showsMedia) {
            CardPictureRow(
                name: "Thumbnail", picture: $card.thumbnail, files: files,
                issues: about(.thumbnail))
            CardPictureRow(
                name: "Image", picture: $card.image, files: files, issues: about(.image))
            CardTextRow(
                "Video URL (HTTPS)", text: $card.video, isAddress: true, issues: about(.video))
            if !card.video.isEmpty {
                Picker("Video format", selection: $card.videoKind) {
                    ForEach(WrittenCard.VideoKind.allCases, id: \.self) { kind in
                        Text(verbatim: kind.name).tag(kind)
                    }
                }
                .pickerStyle(.menu)
                .settingsRow()
            }
        } label: {
            Text("Media").frame(minHeight: 44)
        }
        .settingsRow()
    }
}

extension WrittenCard.VideoKind {
    fileprivate var name: String {
        switch self {
        case .mp4: "MP4"
        case .webm: "WebM"
        case .ogg: "Ogg"
        }
    }
}
