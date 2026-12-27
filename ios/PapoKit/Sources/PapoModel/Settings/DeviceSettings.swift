//! What the person chose for this iPhone: one value for every account, never sent to a server. What
//! follows an account is its server's, what the shared SDK keeps for a device stays with it, and what
//! may open without a question is `LinkTrust`'s.

public import Foundation
public import Observation

/// Every property starts with what the app does for somebody who never opened its settings, and is
/// stored as soon as it changes.
@MainActor
@Observable
public final class DeviceSettings {
    /// Whether the keyboard's return key sends what is written, instead of breaking the line.
    public var sendsOnReturn: Bool { didSet { keep(sendsOnReturn, as: .sendsOnReturn) } }

    /// Whether an empty field has the microphone beside it that records a voice message.
    public var offersVoiceMessages: Bool {
        didSet { keep(offersVoiceMessages, as: .offersVoiceMessages) }
    }

    /// Whether GIFs have a button of their own in the field, and not a place in the emoji's panel.
    public var separatesGifButton: Bool {
        didSet { keep(separatesGifButton, as: .separatesGifButton) }
    }

    /// Whether a conversation opens at its newest message, and not where the person left it.
    public var opensAtNewest: Bool { didSet { keep(opensAtNewest, as: .opensAtNewest) } }

    /// Whether the messages that a jump to the newest skipped are kept in mind and led back to.
    public var showsHourglass: Bool { didSet { keep(showsHourglass, as: .showsHourglass) } }

    public var appearance: Appearance { didSet { keep(appearance.stored, as: .appearance) } }

    public var messages: MessageLook { didSet { keep(messages.stored, as: .messages) } }

    /// How many steps larger than the iPhone's own text Papo's is, or smaller when negative.
    public var textSizeSteps: Int { didSet { keep(textSizeSteps, as: .textSizeSteps) } }
    public static let mostTextSizeSteps = 3

    /// Whether pictures, sounds and films go without their metadata, and under a random name, unless
    /// the person decides otherwise for one of them. It counts for a file when it is attached.
    public var anonymizesAttachments: Bool {
        didSet { keep(anonymizesAttachments, as: .anonymizesAttachments) }
    }

    /// What becomes of a video when it is attached. Its options can say otherwise.
    public var compactsVideos: CompactVideos {
        didSet { keep(compactsVideos.rawValue, as: .compactsVideos) }
    }

    /// Whether a channel says for a moment what it is about when it opens.
    public var showsDescription: Bool { didSet { keep(showsDescription, as: .showsDescription) } }

    /// Whether GIFs and the server's emoji move by themselves.
    public var animatesPictures: Bool { didSet { keep(animatesPictures, as: .animatesPictures) } }

    /// How much room the videos may take that were played to the end.
    public var videoSpace: VideoSpace {
        didSet { keep(videoSpace.megabytes, as: .videoSpace) }
    }

    /// How a link is drawn whose card shows below the text.
    public var cardLinks: CardLinks { didSet { keep(cardLinks.rawValue, as: .cardLinks) } }

    /// How the person is heard in calls, and hears them.
    public var voice: VoiceSettings { didSet { keep(voice.stored, as: .voice) } }

    /// The names under which the choices are stored. They stay as they are once a version is out, as
    /// do those of the ways to draw a link and to make a video smaller.
    private enum Key: String {
        case sendsOnReturn = "settings.sendsOnReturn"
        case offersVoiceMessages = "settings.offersVoiceMessages"
        case separatesGifButton = "settings.separatesGifButton"
        case opensAtNewest = "settings.opensAtNewest"
        case showsHourglass = "settings.showsHourglass"
        case anonymizesAttachments = "settings.anonymizesAttachments"
        case compactsVideos = "settings.compactsVideos"
        case showsDescription = "settings.showsDescription"
        case animatesPictures = "settings.animatesPictures"
        case videoSpace = "settings.videoSpaceMegabytes"
        case cardLinks = "settings.cardLinks"
        case appearance = "settings.appearance"
        case messages = "settings.messages"
        case textSizeSteps = "settings.textSizeSteps"
        case voice = "settings.voice"
    }

    @ObservationIgnored private let store: UserDefaults

    public init(store: UserDefaults = .standard) {
        self.store = store
        sendsOnReturn = store.choice(Key.sendsOnReturn.rawValue) ?? false
        offersVoiceMessages = store.choice(Key.offersVoiceMessages.rawValue) ?? true
        separatesGifButton = store.choice(Key.separatesGifButton.rawValue) ?? true
        opensAtNewest = store.choice(Key.opensAtNewest.rawValue) ?? true
        showsHourglass = store.choice(Key.showsHourglass.rawValue) ?? true
        anonymizesAttachments = store.choice(Key.anonymizesAttachments.rawValue) ?? false
        compactsVideos =
            store.choice(Key.compactsVideos.rawValue).flatMap(CompactVideos.init) ?? .off
        showsDescription = store.choice(Key.showsDescription.rawValue) ?? false
        animatesPictures = store.choice(Key.animatesPictures.rawValue) ?? true
        videoSpace =
            store.choice(Key.videoSpace.rawValue).flatMap(VideoSpace.init(megabytes:)) ?? .half
        cardLinks = store.choice(Key.cardLinks.rawValue).flatMap(CardLinks.init) ?? .inCard
        appearance = Appearance(stored: store.choice(Key.appearance.rawValue) ?? [:])
        messages = MessageLook(stored: store.choice(Key.messages.rawValue) ?? [:])
        voice = VoiceSettings(stored: store.choice(Key.voice.rawValue) ?? [:])
        let most = Self.mostTextSizeSteps
        textSizeSteps = min(max(store.choice(Key.textSizeSteps.rawValue) ?? 0, -most), most)
    }

    private func keep(_ value: Any, as key: Key) {
        store.set(value, forKey: key.rawValue)
    }
}

/// The room for videos that were played to the end. A larger one plays all the same and is not kept.
public enum VideoSpace: CaseIterable, Sendable {
    case none, quarter, half, whole

    public var megabytes: Int {
        switch self {
        case .none: 0
        case .quarter: 256
        case .half: 512
        case .whole: 1024
        }
    }

    public var bytes: UInt64 { UInt64(megabytes) * 1024 * 1024 }

    init?(megabytes: Int) {
        guard let space = Self.allCases.first(where: { $0.megabytes == megabytes }) else {
            return nil
        }
        self = space
    }
}

extension UserDefaults {
    /// Nil when nothing was chosen, or when what is stored is something else.
    fileprivate func choice<Value>(_ key: String) -> Value? { object(forKey: key) as? Value }
}
