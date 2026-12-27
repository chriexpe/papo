//! A card that the person writes themselves, beside the text of a message. The SDK says what a server
//! takes and what the card will look like; this is what the page that writes one changes.

public import Foundation
public import PapoFFI

public struct WrittenCard: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public var title = ""
    public var text = ""
    /// The page that the title opens.
    public var link = ""
    /// Of the line beside the card.
    public var colour: FfiRgb?
    public var site = ""
    public var author = ""
    public var authorLink = ""
    /// The address of a picture.
    public var authorIcon = ""
    public var footer = ""
    public var thumbnail = Picture.none
    public var image = Picture.none
    /// The address of a video. The server wants to know its kind, which most addresses end with.
    public var video = "" {
        didSet { if let kind = VideoKind(ofLink: video) { videoKind = kind } }
    }
    public var videoKind = VideoKind.mp4
    public var fields: [Field] = []

    public init() {}

    public enum Picture: Hashable, Sendable {
        case none
        case link(String)
        /// A file of the same message, which shows in the card then. It is told apart by `key`, because
        /// it can get another name. `name` is the last one that is known, for when it is gone.
        case file(key: UUID, name: String)
    }

    /// A name and a value.
    public struct Field: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public var name = ""
        public var value = ""
        /// Whether it may stand beside others that say so too.
        public var isInline = false

        public init() {}
    }

    public enum VideoKind: String, CaseIterable, Sendable {
        case mp4 = "video/mp4"
        case webm = "video/webm"
        case ogg = "video/ogg"

        init?(ofLink link: String) {
            switch URL(string: link)?.pathExtension.lowercased() {
            case "mp4", "m4v": self = .mp4
            case "webm": self = .webm
            case "ogv", "ogg": self = .ogg
            default: return nil
            }
        }
    }
}

// MARK: - As the SDK has it

extension WrittenCard {
    /// `files` are those of the message.
    @MainActor
    init(_ input: FfiEmbedInput, files: [DraftAttachment] = []) {
        title = input.title ?? ""
        text = input.description ?? ""
        link = input.url ?? ""
        colour = input.color.flatMap(FfiRgb.init(hex:))
        site = input.siteName ?? ""
        author = input.author?.name ?? ""
        authorLink = input.author?.url ?? ""
        authorIcon = input.author?.iconUrl ?? ""
        footer = input.footer?.text ?? ""
        thumbnail = Picture(input.thumbnail, files: files)
        image = Picture(input.image, files: files)
        video = input.video?.url ?? ""
        let kind = input.video?.mimeType.flatMap(VideoKind.init(rawValue:))
        videoKind = kind ?? VideoKind(ofLink: video) ?? .mp4
        fields = (input.fields ?? []).map { input in
            var field = Field()
            field.name = input.name
            field.value = input.value
            field.isInline = input.inline ?? false
            return field
        }
    }

    /// What was left empty is not in it, nor is a field in which nothing was written.
    @MainActor
    func input(files: [DraftAttachment]) -> FfiEmbedInput {
        let hasAuthor = [author, authorLink, authorIcon].contains { $0.filled != nil }
        let written = fields.filter { $0.name.filled != nil || $0.value.filled != nil }
        return FfiEmbedInput(
            title: title.filled,
            description: text.filled,
            url: link.address,
            color: colour?.hex,
            siteName: site.filled,
            author: hasAuthor
                ? FfiEmbedAuthorInput(
                    name: author.filled, url: authorLink.address, iconUrl: authorIcon.address)
                : nil,
            footer: footer.filled.map { FfiEmbedFooterInput(text: $0) },
            thumbnail: thumbnail.input(files: files),
            image: image.input(files: files),
            video: video.address.map {
                FfiEmbedMediaInput(url: $0, attachmentName: nil, mimeType: videoKind.rawValue)
            },
            fields: written.isEmpty
                ? nil
                : written.map {
                    FfiEmbedFieldInput(name: $0.name, value: $0.value, inline: $0.isInline)
                })
    }
}

extension WrittenCard.Picture {
    @MainActor
    fileprivate init(_ input: FfiEmbedMediaInput?, files: [DraftAttachment]) {
        if let name = input?.attachmentName {
            let file = files.first { $0.name == name }
            self = .file(key: file?.key ?? UUID(), name: name)
        } else {
            self = input?.url.map(Self.link) ?? .none
        }
    }

    @MainActor
    fileprivate func input(files: [DraftAttachment]) -> FfiEmbedMediaInput? {
        switch self {
        case .none: nil
        case .link(let link):
            // Also an empty one: a picture was asked for, and the SDK says that its address is missing.
            FfiEmbedMediaInput(url: link.address ?? "", attachmentName: nil, mimeType: nil)
        case .file(let key, let name):
            FfiEmbedMediaInput(
                url: nil, attachmentName: files.first { $0.key == key }?.name ?? name,
                mimeType: nil)
        }
    }
}

extension String {
    fileprivate var filled: String? { contains { !$0.isWhitespace } ? self : nil }

    fileprivate var address: String? {
        filled?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Rules and look

extension [WrittenCard] {
    /// How many cards one message can have.
    public static var most: Int { Int(customEmbedLimit()) }

    /// Every rule of the server that they break in a message with these files. Nobody can cover a
    /// picture that a card shows, so a file that is a spoiler does not count.
    @MainActor
    public func issues(files: [DraftAttachment]) -> [FfiEmbedInputIssue] {
        guard !isEmpty else { return [] }
        let issues = checkCustomEmbeds(
            inputs: map { $0.input(files: files) },
            attachmentNames: files.filter { !$0.options.isSpoiler }.map(\.name))
        // A name is all that is sent, and another file can have the same.
        let unclear = enumerated().flatMap { index, card in
            card.unclearPictures(files: files).map { part in
                FfiEmbedInputIssue(embedIndex: UInt64(index), part: part, problem: .attachment)
            }
        }
        return issues + unclear.filter { !issues.contains($0) }
    }
}

extension WrittenCard {
    /// The pictures whose file is gone, covered, or not the only one with its name.
    @MainActor
    fileprivate func unclearPictures(files: [DraftAttachment]) -> [FfiEmbedInputPart] {
        [(thumbnail, FfiEmbedInputPart.thumbnail), (image, .image)].compactMap { picture, part in
            guard case .file(let key, _) = picture else { return nil }
            guard let file = files.first(where: { $0.key == key }), !file.options.isSpoiler,
                files.count(where: { $0.name == file.name }) == 1
            else { return part }
            return nil
        }
    }
}

extension WrittenCard.Field {
    /// The rules that this one breaks. Those of a whole card do not say in which field.
    @MainActor
    public var issues: [FfiEmbedInputIssue] {
        var card = WrittenCard()
        card.fields = [self]
        return [card].issues(files: []).filter { $0.part == .fieldName || $0.part == .fieldValue }
    }
}

extension FfiEmbedInputIssue {
    /// Whether it is about all the cards of the message and not about one of them.
    public var isAboutAll: Bool { part == .embeds || part == .totalText }
}

extension WrittenCard {
    /// Whether nothing was written in it. Not of a picture whose address is still missing.
    @MainActor
    public var isBlank: Bool { input(files: []) == WrittenCard().input(files: []) }

    public var hasMedia: Bool { thumbnail != .none || image != .none || video.filled != nil }

    public var hasAuthorOrFooter: Bool {
        [author, authorLink, authorIcon, footer].contains { $0.filled != nil }
    }

    public static var mostFields: Int { Int(customEmbedFieldLimit()) }

    /// The card as it will look, without its pictures and its video: the server fetches those. Nil when
    /// it has nothing else.
    @MainActor
    public func preview(files: [DraftAttachment] = []) -> LinkPreview? {
        LinkPreview(written: input(files: files), id: id.uuidString)
    }
}

extension LinkPreview {
    /// Those of a message whose cards the server does not have yet.
    static func written(_ cards: [FfiEmbedInput]) -> [LinkPreview] {
        cards.enumerated().compactMap { LinkPreview(written: $1, id: "written-\($0)") }
    }

    /// `id` must differ from those of the other cards beside it.
    init?(written input: FfiEmbedInput, id: String) {
        guard let card = authoredEmbedCard(input: input) else { return nil }
        self.init(id: id, page: nil, shown: .card(LinkCard(card, card.snapshot())))
    }
}
