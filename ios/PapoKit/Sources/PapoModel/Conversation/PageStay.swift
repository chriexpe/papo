//! How long the work of an open page goes on: until the page is left, and not only out of sight, as
//! under a video that fills the screen. Whether it was left is for the caller to say.

import Observation

/// Keep one for each piece of work, together with the page: the work ends with it at the latest.
@MainActor
public final class PageStay {
    /// Nil before the page shows, and once it was left.
    private var work: Task<Void, Never>?
    /// Looks whether the page is left while it is out of sight.
    private var watch: Task<Void, Never>?

    public init() {}

    deinit {
        work?.cancel()
        watch?.cancel()
    }

    /// Call it when the page comes into sight. Work that went on meanwhile is not started again.
    public func begin(_ work: @escaping @MainActor () async -> Void) {
        watch?.cancel()
        guard self.work == nil else { return }
        self.work = Task { await work() }
    }

    /// Goes on with this instead, for something else than before. Not on a page that was left, which
    /// begins again when it comes back.
    public func change(to work: @escaping @MainActor () async -> Void) {
        guard self.work != nil else { return }
        self.work?.cancel()
        self.work = Task { await work() }
    }

    /// Call it when the page goes out of sight. The work ends as soon as `isOpen` says that the page
    /// was left, which may be now or never. `isOpen` reads what can be observed.
    public func hide(while isOpen: @escaping @MainActor () -> Bool) {
        watch?.cancel()
        guard isOpen() else { return end() }
        watch = Task { [weak self] in
            for await isOpen in Observations({ isOpen() }) where !isOpen { break }
            // The page may be back already.
            guard !Task.isCancelled else { return }
            self?.end()
        }
    }

    private func end() {
        work?.cancel()
        work = nil
    }
}
