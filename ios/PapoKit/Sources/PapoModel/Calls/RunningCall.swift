//! The one call of the app, on whichever account: joining, leaving, the microphone and the sound, and
//! what is left to say about it once it is over. How a call runs is the SDK's, what it looks like is
//! the screens'.

public import Observation
public import PapoFFI

/// A voice channel as the account sees it.
public struct CallPlace: Hashable, Sendable {
    public let account: FfiAccountId
    public let channelId: String

    public init(account: FfiAccountId, channelId: String) {
        self.account = account
        self.channelId = channelId
    }
}

@MainActor
@Observable
public final class RunningCall {
    public enum Standing: Equatable {
        case none
        /// Asked for, and the server has not heard of it yet. The last call may still be on its way out.
        case starting(CallPlace)
        case running(FfiActiveCallData)
        /// Said until the person moves on.
        case over(CallPlace, FfiAfterCall)
    }

    /// The person wants to be heard and does not let the app use the microphone. The screen that
    /// tells them sets it back.
    public var missesMicrophone = false
    /// The same of the camera, when the person wants to be seen.
    public var missesCamera = false
    /// Who is in the call that runs.
    public let people = CallPeople()
    /// What they show.
    public let videos: CallVideos
    /// What is wrong with the call that runs.
    public private(set) var trouble: FfiCallTrouble?

    /// The voice channel that the person is in or on the way to. It changes with the call alone, and
    /// not with everything that is known about it.
    public private(set) var place: CallPlace?

    private var asked: CallPlace? { didSet { updatePlace() } }
    private var running: FfiActiveCallData? { didSet { updatePlace() } }
    private var past: (place: CallPlace, after: FfiAfterCall)?

    let client: FfiClient
    private let device: any CallDevice
    /// Counts what the person asked for, so that what they asked before no longer counts.
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var lastStart: Task<Void, Never>?
    /// The one that the person left, or that another one took the place of. It may still be heard of.
    @ObservationIgnored private var left: Attempt?
    /// The SDK goes on saying how the last call ended. It is news only once.
    @ObservationIgnored private var lastEnd: Attempt?
    @ObservationIgnored private var hasSound = false

    public init(client: FfiClient, device: any CallDevice) {
        self.client = client
        self.device = device
        videos = CallVideos(client: client, talkers: people.talkers)
    }

    public var standing: Standing {
        if let asked { return .starting(asked) }
        if let running { return .running(running) }
        if let past { return .over(past.place, past.after) }
        return .none
    }

    /// Whether the call that the person asked for is still on its way. The one before may go on until
    /// then, and `people` are still its.
    public var isStarting: Bool { asked != nil }

    /// Whether there is a call, or one is on its way. The microphone is for it alone then.
    public var isUnderway: Bool { asked != nil || running != nil }

    /// What there is to say about the last attempt to be in this call. It is there also while the
    /// call goes on that the person did not get away from.
    public func after(_ place: CallPlace) -> FfiAfterCall? {
        past?.place == place ? past?.after : nil
    }

    /// Leaves the call that runs and joins this one. Does nothing when the person is in it or on the
    /// way there.
    ///
    /// Without a microphone that the app may use, the person only listens.
    public func join(_ place: CallPlace, with settings: FfiCallSettings) async {
        guard asked != place, asked != nil || running?.place != place else { return }
        request += 1
        let (request, earlier) = (request, lastStart)
        (asked, past) = (place, nil)
        left = running?.id ?? left
        // One after the other: of two at once, either could end up as the call that runs.
        let start = Task {
            await earlier?.value
            await self.start(place, with: settings, for: request)
        }
        lastStart = start
        await start.value
    }

    private func start(
        _ place: CallPlace, with settings: FfiCallSettings, for request: Int
    ) async {
        guard request == self.request else { return }
        var settings = settings
        if settings.audio == .live, !(await device.mayUseMicrophone()) {
            settings.audio = .micOff
            missesMicrophone = true
        }
        if settings.cameraOn, !(await device.mayUseCamera()) {
            settings.cameraOn = false
            missesCamera = true
        }
        guard request == self.request else { return }
        hasSound = true
        await device.takeSound()
        guard request == self.request else { return settle() }
        do {
            let call = try await client.switchCall(
                account: place.account, channelId: place.channelId, settings: settings)
            // From here on the client's own words show it. They may have come already.
            if request != self.request { call.leave() }
        } catch {
            guard request == self.request else { return }
            asked = nil
            // The one before goes on when the SDK refused before it ended that one.
            if running?.id == left { left = nil }
            past = afterRefusedCall(error: error as? FfiCallError ?? .Unrecognized)
                .map { (place, $0) }
            settle()
        }
    }

    /// Leaves the call, or does not join it after all. Never asks: joining again is one press.
    public func leave() {
        request += 1
        left = running?.id ?? left
        asked = nil
        run(nil)
        client.activeCall()?.leave()
        settle()
    }

    /// The person moved on or does not want to read it any more.
    public func forgetPast() {
        past = nil
    }

    public func setMicrophone(on: Bool) async {
        if on, !(await device.mayUseMicrophone()) {
            missesMicrophone = true
            return
        }
        try? client.activeCall()?.setMuted(muted: !on)
    }

    /// Shows the person to the others, or stops it.
    public func setCamera(on: Bool) async {
        // Whoever answers iOS's question may be in another call by then, and is not shown there.
        guard let call = client.activeCall() else { return }
        if on, !(await device.mayUseCamera()) {
            missesCamera = true
            return
        }
        try? call.setCamera(on: on)
    }

    /// From the camera at the front to the one at the back, or the other way.
    public func turnCameraAround() {
        guard let running else { return }
        try? client.activeCall()?.setCameraFacing(
            facing: running.settings.cameraFacing == .front ? .back : .front)
    }

    /// Turns off what the others say, and the microphone with it.
    public func setSound(on: Bool) {
        try? client.activeCall()?.setSoundOff(off: !on)
    }

    /// iOS gave the sound to something else, such as a phone call. The microphone stays off
    /// afterwards, until the person turns it on.
    public func soundWasTaken() {
        try? client.activeCall()?.audioFocusLost()
    }

    public func soundCameBack() {
        try? client.activeCall()?.audioFocusRegained()
    }

    /// The sound goes another way than before, as after headphones were connected.
    public func soundMoved() {
        try? client.activeCall()?.devicesChanged()
    }

    /// Follows the client until it closes or the task is cancelled. A new call starts again from
    /// what is known then.
    public func follow() async throws {
        try await PapoModel.follow(client.subscribeClientCall()) { self.show($0) }
    }

    private func show(_ view: FfiClientCallView) {
        switch view {
        case .none, .unrecognized:
            run(nil)
        case .active(let call):
            let data = call.data()
            if data.id == left {
                // It goes on as long as nothing took its place.
                if asked != nil { run(call) }
            } else {
                run(call)
                if asked == data.place { asked = nil }
            }
        case .ended(let account, let number, let channelId, let reason):
            run(nil)
            let ended = Attempt(account: account, number: number)
            guard ended != lastEnd else { break }
            lastEnd = ended
            // It made room for the one that the person asked for, which may be in the same place.
            guard asked == nil || ended != left else { break }
            let place = CallPlace(account: account, channelId: channelId)
            asked = nil
            past = afterCall(reason: reason).map { (place, $0) }
        }
        settle()
    }

    private func run(_ call: FfiActiveCallView?) {
        running = call?.data()
        let trouble = call.flatMap { callTrouble(active: $0) }
        if self.trouble != trouble { self.trouble = trouble }
        if let call {
            people.show(call)
            videos.show(call, people: people.people)
        } else {
            people.clear()
            videos.clear()
        }
    }

    private func updatePlace() {
        let place = asked ?? running?.place
        if self.place != place { self.place = place }
    }

    private func settle() {
        guard hasSound, asked == nil, running == nil else { return }
        hasSound = false
        device.giveSoundBack()
    }
}

/// One time that somebody was in a call, or tried to be.
public struct Attempt: Equatable, Sendable {
    let account: FfiAccountId
    let number: UInt64
}

extension FfiActiveCallData {
    public var place: CallPlace { CallPlace(account: account, channelId: channelId) }

    var id: Attempt { Attempt(account: account, number: attempt) }
}

extension FfiClientCallSubscription: SdkSubscription {}
