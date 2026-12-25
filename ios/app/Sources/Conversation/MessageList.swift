//! The messages of one window, for as long as that window shows. It says which rows are on screen
//! and whether something was presented over them, and goes where it is sent; what that means is
//! `ConversationVisit`'s. Rows are drawn in `Messages`, and `MessageListController` keeps them in
//! place.

import PapoFFI
import PapoModel
import SwiftUI

struct MessageList: UIViewControllerRepresentable {
    /// What it shows.
    struct Content: Equatable {
        let image: TimelineImage
        /// The message that the "New messages" line stands above.
        let newLine: String?

        var rows: [ListRow] { image.rows.listRows(newLine: newLine) }

        static func == (one: Content, other: Content) -> Bool {
            one.image.revision == other.image.revision && one.newLine == other.newLine
        }
    }

    /// How much of the list something lies over, in points. It goes on behind the bars and past the
    /// screen.
    struct Covered: Equatable {
        /// From its upper edge to the end of the title row.
        var top: CGFloat = 0
        /// From the upper edge of the composer to its lower one.
        var bottom: CGFloat = 0
        /// Below the title row, by what unfolds there. The rows do not make room for that.
        var unfolded: CGFloat = 0
        /// Above the composer, by what is offered over the field. Nor do they for that.
        var offered: CGFloat = 0
    }

    /// What the list answers with, for the window it was made for.
    struct Answers {
        /// It drew an image and shows these rows of it, `atEnd` with nothing below them. Comes for
        /// every image, whenever other rows show, and where a move ends. `made` is the last of those.
        let drew:
            (_ image: TimelineImage, _ shown: ShownRows, _ atEnd: Bool, _ made: ListMove?) -> Void
        /// It stands there. Comes after `drew`, with every step of a finger as well.
        let stands: (_ position: FfiReadingPosition?, _ made: ListMove?) -> Void
        /// The reader started to drag it.
        let movedByHand: () -> Void
        /// The reader tapped it, also on something that answers by itself.
        let tapped: () -> Void
        /// Something was presented over it, such as a sheet or a file, or went away again. Told
        /// once before anything else.
        let obscured: (_ isObscured: Bool) -> Void
        /// What opens when a row is held.
        let menu: (_ row: TimelineRow) -> UIMenu?
    }

    let content: Content
    /// Where the list opens, and whether new messages arrive in this window. Neither can change:
    /// another window is another list.
    let opening: ListPlace
    let followsNewest: Bool
    /// Where the list goes next.
    let move: ListMove?
    let covered: Covered
    /// The message that a jump landed on.
    let lit: String?
    /// The message that what is written is about, lit for as long as it is.
    let target: String?
    /// Whether the person looks at the messages, and at nothing over them.
    let isWatched: Bool
    let account: OpenAccount
    let actions: MessageActions
    let answers: Answers

    @Environment(AppModel.self) private var model
    @State private var light = JumpLight()
    @State private var swiped = SwipedMessage()
    @State private var motion = ListMotion()

    func makeUIViewController(context: Context) -> MessageListController {
        MessageListController(
            content, opening: opening, followsNewest: followsNewest, move: move, answers: answers,
            swipes: SwipeToReply(moving: swiped, actions: actions), motion: motion
        ) { [account, actions, light, swiped, motion, model] row in
            MessageListRow(
                row: row, account: account, actions: actions, light: light, swiped: swiped,
                motion: motion, model: model)
        }
    }

    func updateUIViewController(_ list: MessageListController, context: Context) {
        light.messageId = lit
        light.targetId = target
        motion.isHalted = !isWatched
        list.covered = covered
        list.show(content)
        list.move = move
    }
}

/// The message that a jump landed on, and the one that what is written is about. Their rows look here
/// by themselves: the light changes no height, so the list has nothing to do.
@Observable final class JumpLight {
    fileprivate(set) var messageId: String?
    fileprivate(set) var targetId: String?
}

/// A row as the list's cells hold it. They inherit nothing from the page around them.
struct MessageListRow: View {
    /// Of the shape that a row has when it stands out from the others.
    private static let margin: CGFloat = 4
    static let cornerRadius: CGFloat = 18

    /// Where that shape lies in `row`.
    static func shapeInsets(of row: ListRow) -> EdgeInsets {
        shapeInsets(continuesGroup: row.continuesGroup && Look.drawn.messages.groupsMessages)
    }

    /// It leaves out the gap above a group, and goes a little past the words, which fill the row.
    private static func shapeInsets(continuesGroup: Bool) -> EdgeInsets {
        let past: CGFloat = 5
        return EdgeInsets(
            top: gapAbove(continuesGroup) - past, leading: margin, bottom: -past, trailing: margin)
    }

    private static func gapAbove(_ continuesGroup: Bool) -> CGFloat {
        continuesGroup ? 0 : Look.drawn.messages.gapAboveGroup
    }

    let row: ListRow
    let account: OpenAccount
    let actions: MessageActions
    let light: JumpLight
    let swiped: SwipedMessage
    let motion: ListMotion
    let model: AppModel

    private var continuesGroup: Bool { row.continuesGroup && Look.drawn.messages.groupsMessages }

    var body: some View {
        TimelineRowView(
            row: row.row, continuesGroup: continuesGroup, account: account, actions: actions
        )
        .overlay { lightOverIt }
        .swipedToReply(row.row.message?.id, gapAbove: Self.gapAbove(continuesGroup), by: swiped)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.listMotion, motion)
        .environment(\.starredMessage, row.row.message?.message)
        .environment(model)
    }

    /// Over the message, which has a ground of its own.
    private var lightOverIt: some View {
        let isOn =
            row.row.message.map { $0.id == light.messageId || $0.id == light.targetId } ?? false
        return RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            .fill(Color.papoLink.opacity(isOn ? 0.12 : 0))
            .padding(Self.shapeInsets(continuesGroup: continuesGroup))
            .animation(.easeOut(duration: 0.3), value: isOn)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
