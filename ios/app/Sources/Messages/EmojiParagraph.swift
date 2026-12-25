//! A paragraph with the server's own emoji between its words. Each has its square from the start, so
//! that nothing moves when its picture arrives, or never does.

import PapoFFI
import PapoModel
import SwiftUI

struct EmojiParagraph: View {
    let runs: [MessageText.Run]
    let style: MessageTextStyle
    /// The spoilers that nobody revealed yet.
    let hidden: Set<Int>

    @ScaledMetric(relativeTo: .body) private var small: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var large: CGFloat = 72
    private var squares = EmojiSquares()

    init(runs: [MessageText.Run], style: MessageTextStyle, hidden: Set<Int>) {
        self.runs = runs
        self.style = style
        self.hidden = hidden
    }

    private var side: CGFloat { style.isLarge ? large : small }

    var body: some View {
        text.loading(runs.emoji, into: squares, side: side, for: style.account)
    }

    /// Put together the way "\(first)\(second)" is, for as many parts as there are.
    private var text: Text {
        let block = UIImage.block(side)
        var whole = LocalizedStringKey.StringInterpolation(
            literalCapacity: 0, interpolationCount: runs.count)
        var words: [MessageText.Run] = []
        for run in runs {
            if case .emoji(let id, let name) = run.content {
                if !words.isEmpty { whole.appendInterpolation(text(words)) }
                words = []
                let isHidden = run.spoiler.map(hidden.contains) ?? false
                let picture =
                    isHidden ? nil : squares.square(of: id, side: side, for: style.account)
                whole.appendInterpolation(
                    text(picture ?? block, named: name, isHidden: isHidden))
            } else {
                words.append(run)
            }
        }
        if !words.isEmpty { whole.appendInterpolation(text(words)) }
        return Text(LocalizedStringKey(stringInterpolation: whole))
    }

    private func text(_ runs: [MessageText.Run]) -> Text {
        Text(
            AttributedString(
                runs, names: style.names, hiding: hidden, leadsToPeople: style.leadsToPeople))
    }

    private func text(_ square: UIImage, named name: String, isHidden: Bool) -> Text {
        Text(Image(uiImage: square))
            // As the letters beside it, it reaches a little below the line they stand on.
            .baselineOffset(-side * 0.2)
            .foregroundStyle(isHidden ? Color.papoMuted : .papoTile)
            .accessibilityLabel(Text(verbatim: name))
    }
}

extension OpenAccount {
    /// Nil as long as the server's emoji are not known, or when it has none with this ID.
    func emojiRequest(_ emojiId: String, maxPixels: Int) -> Pictures.Request? {
        emojis[emojiId].map { emoji in
            Pictures.Request(
                account: id, source: emoji.source,
                revision: pictureChanges.revision(of: emoji.source), maxPixels: maxPixels)
        }
    }
}

extension UIImage {
    /// The picture in the middle of a square, in its own colours.
    func fitted(_ side: CGFloat) -> UIImage {
        let factor = side / max(size.width, size.height, 1)
        let drawn = CGSize(width: size.width * factor, height: size.height * factor)
        let corner = CGPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
            .image { _ in draw(in: CGRect(origin: corner, size: drawn)) }
            .withRenderingMode(.alwaysOriginal)
    }

    /// A square in whatever colour the text has.
    fileprivate static func block(_ side: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
            .image { $0.fill(CGRect(x: 0, y: 0, width: side, height: side)) }
            .withRenderingMode(.alwaysTemplate)
    }
}
