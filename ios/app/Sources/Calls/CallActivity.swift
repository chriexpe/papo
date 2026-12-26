//! The card of the call on the lock screen, from when somebody joins until the call is over. What it looks
//! like is the widget's.

import ActivityKit
import Dispatch
import Observation
import PapoFFI
import PapoModel

extension AppModel {
    /// Keeps the card right for as long as the app runs.
    func followCallActivity() async {
        CallCommands.onMicrophone = { [call] in await call.setMicrophone(on: $0) }
        CallCommands.onLeave = { [call] in call.leave() }
        // One that the app left behind when it ended in the middle of a call.
        await CallCard.endAll()
        var card: (place: CallPlace, id: String)?
        var told: CallActivityAttributes.ContentState?
        for await (place, state) in Observations({ (self.call.place, self.callCardState) }) {
            if let shown = card, shown.place != place {
                await CallCard.endAll()
                card = nil
            }
            if let place, card == nil || told != state {
                told = state
                if let card {
                    await CallCard.update(card.id, to: state)
                } else {
                    card = CallCard.start(in: channelName(of: place), with: state).map {
                        (place, $0)
                    }
                }
            }
            // iOS keeps count of the changes and leaves some out when there are too many.
            try? await Task.sleep(for: .seconds(1))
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
