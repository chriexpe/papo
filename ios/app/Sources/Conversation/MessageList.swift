//! The messages of one window, for as long as that window shows. It says which rows are on screen
//! and whether something was presented over them, and goes where it is sent; what that means is
//! `ConversationVisit`'s. Rows are drawn in `Messages`, and `ListMover` keeps them in place.
//!
//! Plain on purpose: a UIKit list is to take its place, behind these same inputs and answers.

import PapoFFI
import PapoModel
import SwiftUI

struct MessageList: View {
    let image: TimelineImage
    let opening: ListPlace
    /// Where the list goes next.
    let move: ListMove?
    /// How much lies over the upper end of the rows, below the room that the bar keeps free.
    let covered: CGFloat
    /// The message that the "New messages" line stands above.
    let newLine: String?
    /// The message that a jump landed on.
    let lit: String?
    let account: OpenAccount
    let actions: MessageActions

    @State private var mover: ListMover
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    /// What the list answers with, for the window it was made for.
    struct Answers {
        /// It drew an image and shows these rows of it, `atEnd` with nothing below them. Comes for
        /// every image, whenever other rows show, and where a move ends, but not on the way there.
        let drew: (_ image: TimelineImage, _ shown: ShownRows, _ atEnd: Bool) -> Void
        /// The reader started to drag it.
        let movedByHand: () -> Void
        /// Something was presented over it, such as a sheet or a file, or went away again. Told
        /// once before anything else.
        let obscured: (_ isObscured: Bool) -> Void
    }

    /// `opening` is where the list opens, and `followsNewest` whether new messages arrive in this
    /// window. Neither can change: another window is another list.
    init(
        _ image: TimelineImage, opening: ListPlace, followsNewest: Bool, move: ListMove?,
        covered: CGFloat, newLine: String?, lit: String?, account: OpenAccount,
        actions: MessageActions, answers: Answers
    ) {
        self.image = image
        self.opening = opening
        self.move = move
        self.covered = covered
        self.newLine = newLine
        self.lit = lit
        self.account = account
        self.actions = actions
        _mover = State(
            initialValue: ListMover(
                image, opening: opening, followsNewest: followsNewest, covered: covered,
                answers: answers))
    }

    var body: some View {
        ScrollView {
            // Not lazy: a lazy stack guesses the heights of rows it has not shown, and the end of the
            // list with them.
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(mover.drawn.rows.enumerated()), id: \.element.id) { index, row in
                    self.row(row, at: index)
                }
            }
            // The first message ever can be scrolled out from under the topic.
            .padding(.top, ListMover.roomAboveRows)
            .padding(.bottom, 8)
            .background { ListFinder(mover: mover) }
        }
        .defaultScrollAnchor(opening == .newest ? .bottom : nil, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: image.revision) { mover.show(image) }
        .onChange(of: move) {
            if let move { mover.go(to: move.place) }
        }
        .onChange(of: covered) { mover.covered = covered }
        .onChange(of: reducesMotion, initial: true) { mover.reducesMotion = reducesMotion }
    }

    private func row(_ row: TimelineRow, at index: Int) -> some View {
        TimelineRowView(
            row: row,
            continuesGroup: mover.drawn.rows.continuesGroup(at: index, divider: newLine),
            showsNewLine: row.message.map { $0.id == newLine } ?? false,
            account: account,
            actions: actions
        )
        .overlay { Light(isOn: row.message.map { $0.id == lit } ?? false) }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            mover.measured(row.id, height)
        }
    }
}

/// The page around the list draws itself again for much that is none of the list's concern, such as
/// a badge or the light at its edges. The closures do the same from each of those drawings.
extension MessageList: Equatable {
    nonisolated static func == (one: MessageList, other: MessageList) -> Bool {
        one.image.revision == other.image.revision && one.move == other.move
            && one.covered == other.covered && one.newLine == other.newLine
            && one.lit == other.lit
    }
}

/// Lies over the message that a jump landed on, since a message has a ground of its own.
private struct Light: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(.tint.opacity(isOn ? 0.12 : 0))
            .padding(.horizontal, 4)
            .animation(.easeOut(duration: 0.3), value: isOn)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
