//! The card of the call on the lock screen, from when somebody joins until the call is over. What it looks
//! like is the widget's.

import ActivityKit
import Dispatch
import Observation
import PapoFFI
import PapoModel

/// The one that shows, for the two tasks that change it.
private final class ShownCallCard {
    var card: (place: CallPlace, id: String)?
    var told: CallActivityAttributes.ContentState?

    func end() async {
        (card, told) = (nil, nil)
        await CallCard.endAll()
    }
}

extension AppModel {
    /// Keeps the card right for as long as the app runs.
    func followCallActivity() async {
        let shown = ShownCallCard()
        CallCommands.onMicrophone = { [call] in await call.setMicrophone(on: $0) }
        // iOS may stop the app as soon as this returns: only the call kept it running.
        CallCommands.onLeave = { [call] in
            call.leave()
            await shown.end()
        }
        // One that the app left behind when it ended in the middle of a call.
        await shown.end()
        async let ending: Void = endCallCards(shown)
        for await (place, state) in Observations({ (self.call.place, self.callCardState) }) {
            await tell(state, of: place, on: shown)
            // iOS keeps count of the changes and leaves some out when there are too many.
            try? await Task.sleep(for: .seconds(1))
        }
        await ending
    }

    /// At once and not with the next change, since the app may be in the background without a call now.
    private func endCallCards(_ shown: ShownCallCard) async {
        for await isOver in Observations({ self.call.place == nil }) where isOver {
            BackgroundTime.finish { await shown.end() }
        }
    }

    private func tell(
        _ state: CallActivityAttributes.ContentState, of place: CallPlace?,
        on shown: ShownCallCard
    ) async {
        if shown.card?.place != place { await shown.end() }
        // The call may have ended meanwhile.
        guard let place, place == call.place, shown.told != state else { return }
        shown.told = state
        if let card = shown.card {
            await CallCard.update(card.id, to: state)
        } else {
            shown.card = CallCard.start(in: channelName(of: place), with: state).map {
                (place, $0)
            }
        }
    }

    private var callCardState: CallActivityAttributes.ContentState {
        let line = call.line ?? .trouble(.connecting)
        var isTroubled = false
        if case .trouble = line { isTroubled = true }
        return CallActivityAttributes.ContentState(
            line: line.words, isTroubled: isTroubled, isHeard: call.settings?.audio == .live)
    }
}

/// Finds the card anew each time, since iOS's object for it may not go from one actor to another.
nonisolated enum CallCard {
    typealias Card = Activity<CallActivityAttributes>

    /// Nil when the person does not want such cards from Papo, or the app is not in front.
    static func start(
        in channel: String, with state: CallActivityAttributes.ContentState
    ) -> String? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        return try? Card.request(
            attributes: CallActivityAttributes(channel: channel),
            content: ActivityContent(state: state, staleDate: nil), pushType: nil
        ).id
    }

    static func update(_ id: String, to state: CallActivityAttributes.ContentState) async {
        for card in Card.activities where card.id == id {
            await card.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    /// For the app's own end, which does not wait for anything that is still to be done.
    static func endAllNow() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await endAll()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }

    static func endAll() async {
        for card in Card.activities { await card.end(nil, dismissalPolicy: .immediate) }
    }
}
