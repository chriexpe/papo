//! Sharing this iPhone's screen in the call that runs: asking for it, stopping it, and what is left to
//! say when it did not work. What is captured, and how, is the app's; how it gets to the others is the
//! SDK's.

public import Observation
public import PapoFFI

/// Captures the screen of this iPhone, once the person agreed to it in iOS's own panel.
@MainActor
public protocol ScreenCapture: AnyObject {
    /// Has iOS ask the person, and captures from then on, until nobody holds the source any more. Nil
    /// when they say no, or are asked again meanwhile.
    ///
    /// `ended` hears it when iOS ends the capture by itself, and whether the person told it to.
    func begin(ended: @escaping @MainActor (_ byPerson: Bool) -> Void) async throws
        -> FfiScreenSource?
}

@MainActor
@Observable
public final class ScreenSharing {
    /// The screen could not be shared, or not any longer. Whoever tells the person sets it back.
    public var hasFailed = false
    /// Whether this iPhone can share its screen at all. iOS lets apps do it from 27 on.
    public var isPossible: Bool { capture != nil }

    private let client: FfiClient
    private let capture: (any ScreenCapture)?
    /// Counts what was asked for. Only the newest counts: a call shares one screen.
    @ObservationIgnored private var newest = 0

    public init(client: FfiClient, capture: (any ScreenCapture)?) {
        (self.client, self.capture) = (client, capture)
    }

    /// Asks the person, and shows the screen to the others in the call that ran when they were asked.
    public func start() async {
        guard let capture, let call = client.activeCall() else { return }
        newest += 1
        let this = newest
        do {
            let source = try await capture.begin { [weak self] byPerson in
                guard let self, this == newest else { return }
                // Does nothing in a call that is over.
                try? call.stopScreenShare()
                if !byPerson { hasFailed = true }
            }
            guard let source else { return }
            guard this == newest else { return source.release() }
            // Refused when the person left the call before they answered. The call lets go of it then too.
            try? call.startScreenShare(source: source)
        } catch {
            if this == newest { hasFailed = true }
        }
    }

    public func stop() {
        try? client.activeCall()?.stopScreenShare()
    }
}
