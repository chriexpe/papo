//! Having the SDK cut a sound or a film, or make a film smaller, before the message is sent, so that what
//! fails is still in the field. How far it is and what came of it is for the file's tile.

import Observation
public import PapoFFI

/// How far the SDK is with a changed sound or film.
public enum AttachmentPreparation: Equatable, Sendable {
    /// From 0 to 1.
    case underWay(share: Double)
    case done(PreparedFile)
    case failed

    public var isUnderWay: Bool {
        if case .underWay = self { true } else { false }
    }

    /// What came of it, once that is known.
    public var file: PreparedFile? {
        if case .done(let file) = self { file } else { nil }
    }
}

/// What came of a sound or a film.
public struct PreparedFile: Equatable, Sendable {
    public let sizeBytes: UInt64
    /// Whether it was made smaller, and not only cut.
    public let isSmaller: Bool
    /// Its shorter side in pixels, where that is less than before.
    public let sidePx: UInt32?
    /// The pictures a second of a film that had more.
    public let framesPerSecond: Double?
    /// Why it was not made smaller although it was to be. It goes all the same.
    public let whyNotSmaller: FfiNotCompacted?

    init(sizeBytes: UInt64, report: FfiPreparedReport?, way: FilmSize.Way) {
        self.sizeBytes = sizeBytes
        let isSmaller =
            switch way {
            case .original: false
            case .compact, .smaller: report?.compacted == true
            // One that fits anyway may have been copied only.
            case .fitting: report?.reencoded == true && sizeBytes < report?.sourceBytes ?? 0
            }
        self.isSmaller = isSmaller
        sidePx = report?.shortSide
        framesPerSecond = report?.frameRate.map {
            Double($0.numerator) / Double(max($0.denominator, 1))
        }
        let isTried = way == .compact || way == .smaller
        whyNotSmaller = isTried && !isSmaller ? report?.notCompacted ?? .tooLittleSaved : nil
    }
}

/// One file with one set of changes. It works on until it is released.
@MainActor
@Observable
final class AttachmentPreparing {
    private(set) var state = AttachmentPreparation.underWay(share: 0)
    @ObservationIgnored let source: FfiStagedAttachment
    @ObservationIgnored let edit: FfiAttachmentEdit
    /// What a message holds to have the result.
    @ObservationIgnored private(set) var prepared: FfiPreparedAttachment
    @ObservationIgnored private var following: Task<Void, Never>?

    /// Throws what the SDK refuses before it begins.
    init(
        _ source: FfiStagedAttachment, edit: FfiAttachmentEdit, in session: FfiSession,
        attendance: AppAttendance
    ) throws {
        self.source = source
        self.edit = edit
        let mark = attendance.mark
        prepared = try session.prepareAttachment(source: source, edit: edit)
        following = Task { [weak self] in
            await self?.follow(session, attendance, since: mark)
        }
    }

    func isFor(_ source: FfiStagedAttachment, _ edit: FfiAttachmentEdit) -> Bool {
        (try? prepared.isFor(source: source, edit: edit)) == true
    }

    /// Whether it went well, once that is known.
    func end() async -> Bool {
        await following?.value
        return state != .failed
    }

    /// Ends the work, unless a message has it.
    func release() {
        following?.cancel()
        prepared.release()
    }

    /// `mark` is the attendance's from before the work began.
    private func follow(
        _ session: FfiSession, _ attendance: AppAttendance, since mark: Int
    ) async {
        var mark = mark
        while true {
            let (outcome, wasStopped) = await run()
            guard !Task.isCancelled else { return }
            guard wasStopped, attendance.wasLeft(since: mark) else {
                state = outcome
                return
            }
            // The person left the app meanwhile, and that alone can have been the reason.
            state = .underWay(share: 0)
            await attendance.untilReturned()
            mark = attendance.mark
            guard !Task.isCancelled,
                let next = try? session.prepareAttachment(source: source, edit: edit)
            else {
                state = outcome
                return
            }
            prepared.release()
            prepared = next
        }
    }

    /// Follows what the SDK does now to its end, and says whether the encoder may have been taken away.
    private func run() async -> (AttachmentPreparation, wasStopped: Bool) {
        guard let steps = try? prepared.subscribe() else { return (.failed, false) }
        while let step = try? await steps.next() {
            switch step {
            case .preparing(let permille):
                state = .underWay(share: Double(permille) / 1_000)
            case .ready(let file, let report):
                guard let sizeBytes = try? file.sizeBytes() else { return (.failed, false) }
                let result = PreparedFile(
                    sizeBytes: sizeBytes, report: report, way: FilmSize(of: edit).way)
                return (.done(result), result.whyNotSmaller == .failed)
            case .failed:
                return (.failed, true)
            case .released:
                return (.failed, false)
            }
        }
        return (.failed, false)
    }
}
