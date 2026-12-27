//! The rows of the page of a card: a text, a picture and the fields, each with what is wrong with it.

import PapoFFI
import PapoModel
import SwiftUI

struct CardTextRow: View {
    let name: LocalizedStringKey
    @Binding var text: String
    /// The most lines that it shows at once.
    let lines: Int
    let isAddress: Bool
    let issues: [FfiEmbedInputIssue]

    @FocusState private var isWriting: Bool

    init(
        _ name: LocalizedStringKey, text: Binding<String>, lines: Int = 1, isAddress: Bool = false,
        issues: [FfiEmbedInputIssue] = []
    ) {
        self.name = name
        _text = text
        self.lines = lines
        self.isAddress = isAddress
        self.issues = issues
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                // The field says it too.
                .accessibilityHidden(true)
            if isAddress { field.typesAddress() } else { field }
            ForEach(issues, id: \.self) { CardIssueLine(issue: $0) }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture { isWriting = true }
        .settingsRow()
    }

    private var field: some View {
        TextField(
            name, text: $text, prompt: Text(verbatim: ""), axis: lines > 1 ? .vertical : .horizontal
        )
        .accessibilityLabel(Text(name))
        .lineLimit(1...lines)
        .focused($isWriting)
    }
}

/// No picture, one from an address, or one of the message's own, which shows in the card then.
struct CardPictureRow: View {
    let name: LocalizedStringKey
    @Binding var picture: WrittenCard.Picture
    let files: CardFiles
    let issues: [FfiEmbedInputIssue]

    var body: some View {
        Picker(name, selection: $picture) {
            Text("None").tag(WrittenCard.Picture.none)
            Text("From a link").tag(link)
            ForEach(files.pictures) { file in
                Text(verbatim: file.name).tag(own(file))
            }
            if case .file(let key, let name) = picture,
                !files.pictures.contains(where: { $0.key == key })
            {
                Text(verbatim: name).tag(picture)
            }
        }
        .pickerStyle(.menu)
        .settingsRow()
        if case .link = picture {
            CardTextRow("Image URL (HTTPS)", text: address, isAddress: true, issues: issues)
        } else {
            ForEach(issues, id: \.self) { CardIssueLine(issue: $0).settingsRow() }
        }
    }

    /// The address that is there stays the chosen one while it is written.
    private var link: WrittenCard.Picture {
        if case .link = picture { picture } else { .link("") }
    }

    /// As it is chosen, also under the name that the file had then.
    private func own(_ file: DraftAttachment) -> WrittenCard.Picture {
        if case .file(file.key, _) = picture { return picture }
        return .file(key: file.key, name: file.name)
    }

    private var address: Binding<String> {
        Binding(
            get: { if case .link(let address) = picture { address } else { "" } },
            set: { address in
                // The field writes once more as it goes.
                if case .link = picture { picture = .link(address) }
            })
    }
}

struct CardFieldRows: View {
    @Binding var card: WrittenCard
    @Binding var isOpen: Bool
    let issues: [FfiEmbedInputIssue]

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            ForEach(card.fields) { shown in
                let field = field(shown)
                VStack(alignment: .leading, spacing: 12) {
                    CardTextRow(
                        "Field name", text: field.name,
                        issues: shown.issues.filter { $0.part == .fieldName })
                    CardTextRow(
                        "Field value", text: field.value, lines: 4,
                        issues: shown.issues.filter { $0.part == .fieldValue })
                    Toggle("Show beside other inline fields", isOn: field.isInline)
                }
                .padding(.vertical, 4)
                .settingsRow()
            }
            .onDelete { card.fields.remove(atOffsets: $0) }
            .onMove { card.fields.move(fromOffsets: $0, toOffset: $1) }
            ForEach(issues.filter { $0.part == .fields }, id: \.self) {
                CardIssueLine(issue: $0).settingsRow()
            }
            if card.fields.count < WrittenCard.mostFields {
                Button {
                    card.fields.append(WrittenCard.Field())
                } label: {
                    Label("Add field", image: "plus").frame(minHeight: 44)
                }
                .tint(.papoLink)
                .accessibilityIdentifier("add-field")
                .settingsRow()
            }
        } label: {
            Text("Fields (\(card.fields.count) / \(WrittenCard.mostFields))").frame(minHeight: 44)
        }
        .settingsRow()
    }

    /// By what it is and not by where: a field that is being written in writes once more as it goes.
    private func field(_ shown: WrittenCard.Field) -> Binding<WrittenCard.Field> {
        Binding(
            get: { card.fields.first { $0.id == shown.id } ?? shown },
            set: { field in
                guard let index = card.fields.firstIndex(where: { $0.id == shown.id }) else {
                    return
                }
                card.fields[index] = field
            })
    }
}
