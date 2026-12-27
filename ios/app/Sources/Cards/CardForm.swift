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
    let remove: () -> Void

    @State private var showsAuthor: Bool
    @State private var showsMedia: Bool
    @State private var showsFields: Bool

    init(
        card: Binding<WrittenCard>, account: OpenAccount, files: CardFiles,
        issues: [FfiEmbedInputIssue], remove: @escaping () -> Void
    ) {
        _card = card
        self.account = account
        self.files = files
        self.issues = issues
        self.remove = remove
        // What is in use is not hidden.
        let now = card.wrappedValue
        _showsAuthor = State(initialValue: now.hasAuthorOrFooter)
        _showsMedia = State(initialValue: now.hasMedia)
        _showsFields = State(initialValue: !now.fields.isEmpty)
    }

    var body: some View {
        List {
            Section {
                CardPreview(card: card, account: account, files: files)
                    .accessibilityIdentifier("card-preview")
                    .settingsRow()
            } footer: {
                lines(of: [.embed])
            }
            Section {
                CardTextRow("Title", text: $card.title, issues: about(.title))
                CardTextRow("Description", text: $card.text, lines: 8, issues: about(.description))
                CardTextRow(
                    "Link URL", text: $card.link, isAddress: true, issues: about(.link))
                CardTextRow("Site name", text: $card.site, issues: about(.siteName))
                ColourField(colour: card.colour, isChanging: false) { card.colour = $0 }
                    .settingsRow()
            }
            Section { author }
            Section { media }
            Section { CardFieldRows(card: $card, isOpen: $showsFields, issues: issues) }
            Section {
                DangerRow(name: String(localized: "Remove card"), isChanging: false, act: remove)
                    .accessibilityIdentifier("remove-card")
                    .settingsRow()
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: issues, initial: true) { openWhatIsBroken() }
    }

    private func about(_ part: FfiEmbedInputPart) -> [FfiEmbedInputIssue] {
        issues.filter { $0.part == part }
    }

    private func lines(of parts: [FfiEmbedInputPart]) -> some View {
        ForEach(issues.filter { parts.contains($0.part) }, id: \.self) { CardIssueLine(issue: $0) }
    }

    private func openWhatIsBroken() {
        let parts = Set(issues.map(\.part))
        if !parts.isDisjoint(with: [.author, .authorLink, .authorIcon, .footer]) {
            showsAuthor = true
        }
        if !parts.isDisjoint(with: [.thumbnail, .image, .video]) { showsMedia = true }
        if !parts.isDisjoint(with: [.fields, .fieldName, .fieldValue]) { showsFields = true }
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
