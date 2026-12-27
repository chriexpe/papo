//! Which part of a sound or a film is kept, while somebody tries it out: its two handles, and the
//! playhead between or beside them. Where a handle can go is the SDK's; drawing and playing it are the
//! app's.

import Foundation
import Observation
public import PapoFFI

@MainActor
@Observable
public final class MediaTrim {
    public private(set) var kept: FfiTrimRange
    public private(set) var playheadUs: UInt64
    public let durationUs: UInt64

    /// Nothing tells SwiftUI of its changes, so what it says is copied after each.
    @ObservationIgnored private let selection: FfiTrimSelection

    /// All of what can be cut at `grid`, or what was kept of it before.
    public init(grid: FfiTrimGrid, kept: FfiTrimRange?) {
        selection = FfiTrimSelection(grid: grid, opened: kept)
        self.kept = selection.kept()
        playheadUs = selection.playheadUs()
        durationUs = selection.durationUs()
    }

    /// Nil when it goes as it is.
    public var cut: FfiTrimRange? { kept == whole ? nil : kept }

    private var whole: FfiTrimRange { FfiTrimRange(startUs: 0, endUs: durationUs) }

    // MARK: Places, as shares of the whole from 0 to 1

    public var keptShares: ClosedRange<Double> { share(of: kept.startUs)...share(of: kept.endUs) }
    public var playheadShare: Double { share(of: playheadUs) }

    public func share(of time: UInt64) -> Double { Double(selection.shareOf(atUs: time)) }

    /// The handle that a finger at `share` takes, which reaches as far as `reach`. Without one it moves
    /// the playhead.
    public func handle(at share: Double, reach: Double) -> FfiTrimHandle? {
        selection.handleAt(share: Float(share), grab: Float(reach))
    }

    // MARK: Changes

    public func time(of handle: FfiTrimHandle) -> UInt64 {
        handle == .start ? kept.startUs : kept.endUs
    }

    /// A handle that comes as near to the playhead as `reach` goes there. Says whether it did.
    @discardableResult
    public func move(_ handle: FfiTrimHandle, toShare share: Double, reach: Double) -> Bool {
        let isNear = abs(share - playheadShare) <= reach
        selection.set(
            handle: handle, atUs: isNear ? playheadUs : selection.timeAt(share: Float(share)))
        look()
        return isNear
    }

    /// By a tenth of a second, or as finely as it can be cut when that is coarser.
    public func step(_ handle: FfiTrimHandle, back: Bool) {
        selection.nudge(handle: handle, stepUs: selection.handleStepUs(), back: back)
        look()
    }

    /// Changes nothing when `typed` is no time.
    public func set(_ handle: FfiTrimHandle, typed: String) {
        guard let time = parseTrimTime(typed: typed) else { return }
        selection.set(handle: handle, atUs: time)
        look()
    }

    public func movePlayhead(toShare share: Double) {
        selection.seek(atUs: selection.timeAt(share: Float(share)))
        look()
    }

    public func reset() {
        selection.reset()
        look()
    }

    private func look() {
        kept = selection.kept()
        playheadUs = selection.playheadUs()
    }

    // MARK: Playing

    /// Where a player begins and ends to play what is kept, in its own seconds.
    public var played: ClosedRange<Double> {
        let start = playerSeconds(selection.playFromUs())
        return start...max(start, playerSeconds(kept.endUs))
    }

    /// Takes the playhead to where a player is.
    public func follow(playerSeconds: Double) {
        guard playerSeconds.isFinite, playerSeconds >= 0 else { return }
        let time = selection.gridUsAt(positionMs: UInt64(playerSeconds * 1000))
        selection.seek(atUs: min(time, kept.endUs))
        look()
    }

    /// After all of it was played, so that it can be played again.
    public func rewind() {
        selection.seek(atUs: kept.startUs)
        look()
    }

    /// Where a player finds this time.
    public func playerSeconds(_ time: UInt64) -> Double {
        Double(selection.playerMs(gridUs: time)) / 1000
    }

    /// How large the kept part of a sound of this size gets. The SDK copies what it keeps, so its size
    /// goes by its length but for what else is in the file.
    public func estimatedBytes(of sizeBytes: UInt64) -> UInt64 {
        guard durationUs > 0 else { return sizeBytes }
        return UInt64(Double(sizeBytes) * Double(kept.lengthUs) / Double(durationUs))
    }
}

extension FfiTrimRange {
    public var lengthUs: UInt64 { endUs - min(startUs, endUs) }
}
