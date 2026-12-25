//! The GIFs that an account has at hand, its favorites and the ones it sent last, and how one becomes
//! a favorite. The library is the SDK's, on this device.

public import Observation
public import PapoFFI

/// Those of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class FavoriteGifs {
    /// The newest favorite first, GIPHY's and own copies mixed.
    public private(set) var all: [LibraryGif] = []
    /// The one sent last first.
    public private(set) var recent: [LibraryGif] = []

    /// What `all` has, and what was changed since.
    private var kept: Set<LibraryGif.ID> = []
    /// Whether the library was read. Until then a GIF may be a favorite that is not in `kept`.
    private var isRead = false
    /// What the person wants of each GIF whose change is on its way.
    private var wanted: [KeepableGif.Key: Bool] = [:]
    /// The files of which it is known whether the account has a copy, and those copies.
    private var known: Set<FfiOwnedGifSource> = []
    private var copies: [FfiOwnedGifSource: LibraryGif.ID] = [:]

    @ObservationIgnored private let session: FfiSession

    public enum Failure: Error, Equatable {
        /// There is no room for another copy until one is given up.
        case full
        /// It is too large, or no GIF after all.
        case notKeepable
        case notAdded
        case notRemoved
    }

    init(_ session: FfiSession) {
        self.session = session
    }

    /// Follows the library until the session ends or the task is cancelled. What is known stays when
    /// it cannot be read.
    func follow() async throws {
        let library = try await session.observeExpressions()
        learn(library.snapshot())
        try await PapoModel.follow(library) { self.learn($0) }
    }

    private func learn(_ update: FfiExpressionUpdate) {
        guard case .reset(let library) = update else { return }
        all = library.favorites.compactMap(LibraryGif.init)
        recent = library.recents.compactMap(LibraryGif.init)
        kept = Set(all.map(\.id))
        isRead = true
    }

    /// What the person wants counts from the first moment. Nil while it is not known, which it is of
    /// a message's GIF only after `lookUp`.
    public func contains(_ gif: KeepableGif) -> Bool? {
        if let wanted = wanted[gif.key] { return wanted }
        switch gif {
        case .library(let gif): return isKept(gif.id)
        case .file(let source, _):
            guard known.contains(source) else { return nil }
            guard let copy = copies[source] else { return false }
            return isKept(copy)
        }
    }

    private func isKept(_ id: LibraryGif.ID) -> Bool? {
        if kept.contains(id) { return true }
        return isRead ? false : nil
    }

    /// Finds out whether the account has a copy of a message's GIF.
    public func lookUp(_ gif: KeepableGif) async {
        guard case .file(let source, _) = gif, !known.contains(source) else { return }
        do {
            let copy = try await session.savedOwnedGif(source: source)
            // Meanwhile it can have got one.
            guard !known.contains(source) else { return }
            copies[source] = copy.map { .own($0.id) }
            known.insert(source)
        } catch {
            // Asked again when the message shows again.
        }
    }

    /// Makes `gif` a favorite or takes it out. The changes of one GIF are made one after another; one
    /// that comes while another is on its way only says what is wanted in the end.
    public func set(_ gif: KeepableGif, isFavorite: Bool) async throws(Failure) {
        let key = gif.key
        let isUnderWay = wanted[key] != nil
        wanted[key] = isFavorite
        guard !isUnderWay else { return }
        defer { wanted[key] = nil }
        var written: Bool?
        while let next = wanted[key], next != written {
            do {
                try await write(gif, isFavorite: next)
            } catch {
                throw Failure(error, adding: next)
            }
            written = next
        }
    }

    private func write(_ gif: KeepableGif, isFavorite: Bool) async throws {
        let id: LibraryGif.ID
        switch gif {
        case .library(.giphy(let gif)):
            try await session.favoriteGif(gif: gif, favorite: isFavorite)
            id = .giphy(gif.id)
        case .library(.own(let gif)):
            try await session.favoriteOwnedGif(id: gif.id, favorite: isFavorite)
            id = .own(gif.id)
        case .file(let source, let title):
            if isFavorite {
                id = .own(try await session.acquireOwnedGif(source: source, title: title).id)
                copies[source] = id
                known.insert(source)
            } else if case .own(let copy) = copies[source] {
                try await session.favoriteOwnedGif(id: copy, favorite: false)
                id = .own(copy)
            } else {
                return
            }
        }
        // The library says so a moment later, and the star must not change back until then.
        if isFavorite { kept.insert(id) } else { kept.remove(id) }
    }
}

extension FavoriteGifs.Failure {
    fileprivate init(_ error: any Error, adding isAdded: Bool) {
        self =
            switch error {
            case FfiOwnedGifError.FavoriteLimit: .full
            case FfiOwnedGifError.Unsupported, FfiOwnedGifError.TooLarge, FfiOwnedGifError.Image:
                .notKeepable
            default: isAdded ? .notAdded : .notRemoved
            }
    }
}
