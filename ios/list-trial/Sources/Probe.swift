//! Looks at the list once in every UI update and writes down where everything is drawn. It judges
//! nothing, and it runs only while a moment is measured.

import UIKit

final class Probe {
    weak var title: UIView?
    weak var composer: UIView?
    weak var list: MessageListController?

    private(set) var frames: [Frame] = []
    /// Frames in a row without any movement.
    private(set) var restingFrames = 0
    private var link: UIUpdateLink?

    /// `onFrame` runs after each frame that was written down. What it changes is in the next one.
    ///
    /// Right after the commit, because that is what the frame shows. A `CADisplayLink` runs before
    /// it: it sees the frame before, and can miss one when the main thread is late.
    func start(onFrame: @escaping () -> Void) {
        frames = []
        restingFrames = 0
        let scenes = UIApplication.shared.connectedScenes
        guard let scene = scenes.first as? UIWindowScene else { return }
        let link = UIUpdateLink(windowScene: scene)
        link.addAction(to: .afterCATransactionCommit) { [weak self] _, update in
            guard let self else { return }
            write(look(at: update.modelTime))
            onFrame()
        }
        link.requiresContinuousUpdates = true
        link.isEnabled = true
        self.link = link
    }

    func stop() {
        link?.isEnabled = false
        link = nil
    }

    /// Something is about to change, so the rest so far does not count.
    func expectMovement() { restingFrames = 0 }

    private func write(_ frame: Frame) {
        let isResting = frames.last.map(frame.looksLike) ?? false
        restingFrames = isResting ? restingFrames + 1 : 0
        frames.append(frame)
    }

    /// A layer's presentation is what was last committed, with the animations that run on it.
    private func look(at time: Double) -> Frame {
        var frame = Frame(time: time)
        guard let controller = list, let title, let composer else { return frame }
        let list = controller.list
        guard let drawnList = list.layer.presentation(), let listTop = drawnTop(of: list),
            let titleTop = drawnTop(of: title), let composerTop = drawnTop(of: composer)
        else { return frame }

        frame.isDrawn = true
        frame.titleEnd = titleTop + title.bounds.height
        frame.composerStart = composerTop
        // Not `visibleCells`: Apple does not say whether a row that an animation takes off the
        // screen still counts as one.
        let screen = list.window?.bounds.height ?? 0
        frame.rows = list.subviews
            .compactMap { view in
                guard let number = (view as? MessageCell)?.number,
                    let drawn = view.layer.presentation(), !drawn.isHidden, drawn.opacity > 0
                else { return nil }
                // The list is taller than the screen.
                let top = drawn.frame.minY - drawnList.bounds.minY + listTop
                let bottom = top + drawn.frame.height
                guard bottom > 0, top < screen else { return nil }
                return Frame.Row(number: number, top: top, bottom: bottom)
            }
            .sorted { $0.top < $1.top }

        frame.offset = list.contentOffset.y
        frame.contentHeight = list.contentSize.height
        frame.topInset = list.contentInset.top
        frame.bottomInset = list.contentInset.bottom
        frame.messageCount = controller.messages.count
        frame.newest = controller.messages.last?.number ?? 0
        frame.movedByLayout = list.takeMovementByLayout()
        // UIKit calls a list dragged until its fling has come to rest, and tracked from the first
        // touch, before the rows go with the finger.
        if list.isTracking, list.isDragging {
            frame.finger = list.panGestureRecognizer.translation(in: list.superview).y
        }
        frame.isDecelerating = list.isDecelerating
        frame.isMenuOpen = controller.isMenuOpen
        return frame
    }

    /// The upper edge of a view as it was last drawn, in the window. Nil when it never was.
    ///
    /// Added up by hand: Apple's pages leave open what `convert` does between presentation layers,
    /// but the header says that their `superlayer` is one too.
    private func drawnTop(of view: UIView) -> CGFloat? {
        guard view.window != nil, var layer = view.layer.presentation() else { return nil }
        var top = layer.frame.minY
        while let parent = layer.superlayer {
            top += parent.frame.minY - parent.bounds.minY
            layer = parent
        }
        return top
    }
}
