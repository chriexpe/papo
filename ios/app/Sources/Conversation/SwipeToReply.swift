//! Swiping a message to the left to answer it. The list has one recognizer for all its rows; the row
//! under the finger moves by itself, which changes no height, so the list has nothing to do.
//!
//! To the right, iOS goes back from anywhere on the page. That swipe and scrolling wait until this one
//! has not begun, and this one waits for what moves sideways inside a row.

import PapoFFI
import PapoModel
import SwiftUI
import UIKit

/// The message that a finger swipes. Its row looks here.
@Observable final class SwipedMessage {
    fileprivate(set) var messageId: String?
    fileprivate(set) var swipe = ReplySwipe()
}

/// Lives as long as whoever keeps it.
final class SwipeToReply: NSObject, UIGestureRecognizerDelegate {
    private let swiped: SwipedMessage
    private let actions: MessageActions
    private let recognizer = UIPanGestureRecognizer()

    private weak var list: UICollectionView?
    private weak var page: UIViewController?
    private var messageAt: (IndexPath) -> MessageRow? = { _ in nil }

    /// Under the finger, from when it begins to swipe until it lets go.
    private var message: MessageRow?
    private var tick: UIImpactFeedbackGenerator?

    init(moving swiped: SwipedMessage, actions: MessageActions) {
        self.swiped = swiped
        self.actions = actions
    }

    /// Listens on `list`, which `page` shows. `messageAt` gives the message of a row, if it is one.
    func start(
        on list: UICollectionView, of page: UIViewController,
        messageAt: @escaping (IndexPath) -> MessageRow?
    ) {
        self.list = list
        self.page = page
        self.messageAt = messageAt
        recognizer.addTarget(self, action: #selector(moved))
        recognizer.delegate = self
        list.addGestureRecognizer(recognizer)
    }

    @objc private func moved() {
        switch recognizer.state {
        case .began: begin()
        case .changed: follow()
        case .ended: end(answering: swiped.swipe.answers)
        // iOS took the finger away for something else.
        case .cancelled: end(answering: false)
        default: break
        }
    }

    private func begin() {
        guard let list, let message = answerable(in: list) else { return }
        self.message = message
        // Or the message would jump by what the finger moved until this began.
        recognizer.setTranslation(.zero, in: list)
        swiped.swipe = ReplySwipe()
        swiped.messageId = message.id
        tick = UIImpactFeedbackGenerator(style: .medium, view: list)
        tick?.prepare()
    }

    private func follow() {
        guard message != nil else { return }
        if swiped.swipe.follow(rightward: recognizer.translation(in: list).x) {
            tick?.impactOccurred()
        }
    }

    private func end(answering: Bool) {
        guard let message else { return }
        self.message = nil
        swiped.messageId = nil
        tick = nil
        if answering { actions.reply(message) }
    }

    /// The message under the finger, if the account may answer it.
    private func answerable(in list: UICollectionView) -> MessageRow? {
        guard let path = list.indexPathForItem(at: recognizer.location(in: list)),
            let message = messageAt(path), actions.allowed(message)?.reply == true
        else { return nil }
        return message
    }

    // MARK: - Which swipe it is

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let list else { return false }
        let speed = self.recognizer.velocity(in: list)
        return ReplySwipe.begins(rightward: speed.x, downward: speed.y)
            && answerable(in: list) != nil
    }

    /// Scrolling and going back wait for this one.
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        other === list?.panGestureRecognizer
            || other === page?.navigationController?.interactiveContentPopGestureRecognizer
    }

    /// This one waits for what a row has of its own, such as a wide table.
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer
    ) -> Bool {
        guard other is UIPanGestureRecognizer, let list, let view = other.view, view !== list else {
            return false
        }
        return view.isDescendant(of: list)
    }
}

extension View {
    /// Moves the row of a message along with the finger that swipes it, off the mark that says what
    /// letting go does. `gapAbove` is the part of the row over the message.
    func swipedToReply(
        _ messageId: String?, gapAbove: CGFloat, by swiped: SwipedMessage
    ) -> some View {
        modifier(SwipedToReply(messageId: messageId, gapAbove: gapAbove, swiped: swiped))
    }
}

private struct SwipedToReply: ViewModifier {
    let messageId: String?
    let gapAbove: CGFloat
    let swiped: SwipedMessage

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        // The other rows do not look at the swipe, so that only this one is drawn while it goes on.
        let swipe = messageId != nil && swiped.messageId == messageId ? swiped.swipe : nil
        content
            .offset(x: -(swipe?.distance ?? 0))
            .background(alignment: .trailing) {
                if let swipe { mark(swipe).padding(.trailing, 24).padding(.top, gapAbove) }
            }
            // Under the finger it is where the finger is.
            .animation(
                swipe != nil || reducesMotion ? nil : .easeOut(duration: 0.18),
                value: swipe?.distance)
    }

    private func mark(_ swipe: ReplySwipe) -> some View {
        Image(decorative: "reply")
            .resizable()
            .frame(width: 20, height: 20)
            .foregroundStyle(Color.papoLink)
            .frame(width: 36, height: 36)
            .background(Color.papoSelected, in: .circle)
            .scaleEffect(0.75 + 0.25 * swipe.share)
            .opacity(swipe.share)
    }
}
