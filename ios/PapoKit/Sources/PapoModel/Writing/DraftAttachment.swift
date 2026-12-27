//! One file of a message that is being written: its way into the SDK, and what its tile shows.
//! Which files a message can take is `AttachmentLimits`'.

public import Foundation
import Observation
public import PapoFFI

@MainActor
@Observable
public final class DraftAttachment: Identifiable {
    public enum State: Sendable {
        /// On its way into the SDK. The message can be sent before it is there.
        case copying
        /// The SDK has all of it.
        case ready(FfiStagedAttachment)
        /// It will not come. Without a problem, nobody needs to be told: it was taken out or left to
        /// the outbox, or its account signed out.
        case failed(AttachmentProblem?)
    }

    /// How far the SDK is with a part that is to be cut out of a sound or a film. It does that before
    /// the message is sent, so that a cut that fails is still in the field.
    public enum Preparation: Equatable, Sendable {
        case underWay
        case done(sizeBytes: UInt64)
        case failed
    }

    /// Tells it apart for as long as it is in the message, whatever it is called.
    public let key = UUID()
    /// What the person decided about it. `Composer.apply` changes it.
    public internal(set) var options: AttachmentOptions
    /// Nil until the file was fetched.
    public private(set) var sizeBytes: UInt64?
    public private(set) var state = State.copying

    /// Nil for a file of which nothing is cut out ahead.
    public private(set) var preparation: Preparation?

    public var name: String { options.name }

    /// What an earlier draft stored of it. All but the options is kept as it is, with whatever else
    /// the SDK knows of it.
    @ObservationIgnored private var original: FfiOutgoingAttachment?
    @ObservationIgnored private var input: FfiAttachmentInput?
    @ObservationIgnored private var copying: Task<Void, Never>?
    @ObservationIgnored private var prepared: FfiPreparedAttachment?
    @ObservationIgnored private var preparing: Task<Void, Never>?

    /// A new file, for which `copy` is called next. `name` must not be empty.
    init(name: String) {
        options = AttachmentOptions(name: name.asFileName)
    }

    /// A voice message, which the SDK has already.
    init(_ recording: FfiStagedAttachment, recordedAs name: String) {
        options = AttachmentOptions(name: name.asFileName)
        sizeBytes = try? recording.sizeBytes()
        state = .ready(recording)
    }

    /// A file of a stored draft. It has failed when the SDK no longer has it.
    init(stored: FfiOutgoingAttachment) {
        options = AttachmentOptions(stored)
        guard case .snapshot(let snapshot) = stored.payload, let file = try? snapshot.staged()
        else {
            state = .failed(.unreadable(name: stored.filename))
            return
        }
        sizeBytes = try? file.sizeBytes()
        state = .ready(file)
        original = stored
    }

    /// Whether it is still to be found out if its metadata goes, for which its composer looks into the
    /// file once it is there.
    public var isUndecided: Bool { options.isUndecided }

    var isFailed: Bool {
        if case .failed = state { true } else { false }
    }

    // MARK: Into the SDK

    /// Fetches the file with `load` and copies it. This goes on when the message is sent
    /// meanwhile. `changed` runs once its size is known, and at the end.
    func copy(
        in session: FfiSession, load: @escaping @Sendable () async throws -> PickedFile,
        changed: @escaping @MainActor (DraftAttachment) -> Void
    ) {
        copying = Task {
            do {
                let file = try await load()
                if !file.name.isEmpty {
                    let wasUndecided = isUndecided
                    options = AttachmentOptions(name: file.name.asFileName)
                    if wasUndecided { options.leaveMetadataOpen() }
                }
                let size = UInt64(file.bytes.count)
                guard size <= attachmentLimitBytes() else {
                    throw AttachmentProblem.tooLarge(name: name)
                }
                sizeBytes = size
                changed(self)
                try Task.checkCancellation()
                state = .ready(try await opened(in: session).copy(file.bytes))
            } catch {
                // A message that was sent with it must not wait for it any longer.
                input?.cancel()
                state = .failed(problem(for: error))
            }
            changed(self)
        }
    }

    /// Stops the copying. For a file that no message has.
    func cancel() {
        copying?.cancel()
        // A message that was refused opened it, and fetching the file may not stop at once.
        input?.cancel()
        dropPreparation()
    }

    /// Leaves the file to the outbox, for one that nothing here shows any more. It goes on being
    /// copied for the messages that have it, and the SDK ends that with the last of them.
    func leaveToOutbox() {
        input?.pending().release()
        prepared?.release()
    }

    /// Opened no earlier than needed: it takes one of the few places the SDK has for copying, and
    /// a photo library can take minutes to fetch a film.
    private func opened(in session: FfiSession) throws -> FfiAttachmentInput {
        if let input { return input }
        let input = try session.beginAttachmentInput()
        self.input = input
        return input
    }

    private func problem(for error: any Error) -> AttachmentProblem? {
        switch error {
        case let problem as AttachmentProblem: problem
        case is CancellationError, FfiStagingError.Cancelled, FfiStagingError.Boundary,
            FfiOutgoingError.Session, FfiOutgoingError.Boundary:
            nil
        case FfiStagingError.TooLarge: .tooLarge(name: name)
        case FfiStagingError.Budget, FfiStagingError.Storage, CocoaError.fileWriteOutOfSpace:
            .noRoom
        default: .unreadable(name: name)
        }
    }

    /// What the message will show the file as, going by its name. Nobody knows of a picture before
    /// the file was looked into, which `Composer.pictureData` does.
    public var kindByName: FfiAttachmentKind {
        attachmentKind(mime: "", fileName: name, sizeBytes: sizeBytes)
    }

    // MARK: Cutting ahead

    /// Has the SDK cut out what is kept, unless it did or tried already, and forgets what was cut for
    /// other options.
    func prepare(in session: FfiSession) {
        guard options.kept != nil, case .ready(let file) = state else { return dropPreparation() }
        let edit = edit
        if let prepared, (try? prepared.isFor(source: file, edit: edit)) == true { return }
        dropPreparation()
        // Refused only for what the SDK does when the message is sent.
        guard let next = try? session.prepareAttachment(source: file, edit: edit) else { return }
        prepared = next
        preparation = .underWay
        preparing = Task {
            let outcome: Preparation
            do {
                outcome = .done(sizeBytes: try await next.wait().sizeBytes())
            } catch {
                outcome = .failed
            }
            if prepared === next { preparation = outcome }
        }
    }

    /// Whether the message can go as far as this file's cut is concerned, once that is known.
    func isCutOut() async -> Bool {
        await preparing?.value
        return preparation != .failed
    }

    func dropPreparation() {
        prepared?.release()
        (prepared, preparing, preparation) = (nil, nil, nil)
    }

    // MARK: Out of the draft

    /// What a stored draft holds of it: nothing until the SDK has all of it.
    var stored: FfiOutgoingAttachment? {
        guard case .ready(let file) = state else { return nil }
        return outgoing(original?.payload ?? .staged(file: file))
    }

    /// What a message holds of it, which the SDK sends once the file is there. Throws for a file
    /// that will not come: its message would wait for ever.
    func outgoing(in session: FfiSession) throws -> FfiOutgoingAttachment {
        switch state {
        case .ready(let file):
            outgoing(
                prepared.map { .prepared(file: $0) } ?? original?.payload ?? .staged(file: file))
        case .copying: outgoing(.pending(file: try opened(in: session).pending()))
        case .failed(let problem): throw problem ?? .unreadable(name: name)
        }
    }

    private func outgoing(_ payload: FfiAttachmentPayload) -> FfiOutgoingAttachment {
        FfiOutgoingAttachment(
            filename: name, payload: payload, edit: edit, spoiler: options.isSpoiler)
    }

    private var edit: FfiAttachmentEdit {
        options.applied(to: original?.edit ?? defaultAttachmentEdit())
    }
}
