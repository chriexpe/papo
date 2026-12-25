//! The pictures, videos and files that the SDK keeps on this iPhone so that they need not be downloaded
//! again: how much room they take, and clearing them. How much of it videos may have is
//! `DeviceSettings.videoSpace`.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class MediaCache {
    /// Nil before it was measured, and after that did not work.
    public private(set) var bytes: UInt64?
    /// Whether nothing is known because the first measurement is still on its way.
    public private(set) var isBeingMeasured = false
    public private(set) var isBeingCleared = false
    /// Whether the last clearing left something behind that it should have taken.
    public private(set) var hasFailed = false

    @ObservationIgnored private let client: FfiClient

    public init(client: FfiClient) {
        self.client = client
    }

    public func measure() async {
        isBeingMeasured = bytes == nil
        defer { isBeingMeasured = false }
        let report = try? await client.diskUsage()
        // The SDK counts videos on their own. Clearing takes both.
        bytes = report.map { $0.mediaBytes + $0.videoBytes }
    }

    /// Takes the media of every account that is signed in. What is written, waits to be sent or is a
    /// favorite stays. Then measures again: something can be loading at that moment, or remain.
    public func clear() async {
        guard !isBeingCleared else { return }
        isBeingCleared = true
        hasFailed = false
        defer { isBeingCleared = false }
        let isCleared = (try? await client.clearSignedInMediaCache()) ?? false
        await measure()
        hasFailed = !isCleared
    }
}
