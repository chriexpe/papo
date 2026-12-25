import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CardArrangementTests {
    /// Words of so many lines at the width of a whole card, each line 20 high, and other parts 30 high.
    private struct Words {
        var text = 0.0
        var title = 0.5

        /// Narrower words take more lines.
        private func lines(_ whole: Double, _ width: CGFloat) -> Int {
            Int((whole * Double(Self.card / width)).rounded(.up))
        }

        static let card: CGFloat = 300

        func ruler(for card: LinkCard) -> CardArrangement.Ruler {
            func height(_ part: LinkCard.Part, _ width: CGFloat, spare: Int) -> CGFloat {
                switch part {
                case .text: CGFloat(min(lines(text, width), card.textLines + spare)) * 20
                case .title: CGFloat(min(lines(title, width), 3)) * 20
                default: 30
                }
            }
            return CardArrangement.Ruler(
                height: { part, width, room in
                    guard card.parts.contains(part) else { return 0 }
                    let whole = height(part, width, spare: 0)
                    let fitting = room.map { max(($0 / 20).rounded(.down), 1) * 20 } ?? whole
                    return min(whole, fitting)
                },
                heightWithMore: { height($0, $1, spare: 1) },
                heightOfShortTitle: { CGFloat(min(lines(title, $0), 2)) * 20 })
        }
    }

    private func arrange(
        _ row: MessageRow, _ words: Words, width: CGFloat = Words.card,
        narrowestWords: CGFloat = 120,
        opensMore: Bool = true
    ) throws -> CardArrangement {
        let card = try #require(row.previews.first?.card)
        return CardArrangement(
            of: card, width: width, narrowestWords: narrowestWords, opensMore: opensMore,
            ruler: words.ruler(for: card))
    }

    private static let tall = FfiProofPicture.test("tall.png", width: 900, height: 1600)

    @Test(.timeLimit(.minutes(1)))
    func readMoreIsThereOnlyWhenTheTextIsCutAndCoversIt() async throws {
        try await withCard(.post) { _, row in
            let whole = try arrange(row, Words(text: 8))
            #expect(whole.places[.more] == nil && whole.places[.text]?.height == 160)
            // Head, text and time, with 6 between them.
            #expect(whole.places[.text]?.minY == 36 && whole.size.height == 268)

            let cut = try arrange(row, Words(text: 9))
            let text = try #require(cut.places[.text])
            let more = try #require(cut.places[.more])
            #expect(text.height == 160 && more.minY == text.minY && more.maxY == text.maxY + 36)
            #expect(cut.size.height == whole.size.height + 36)

            // Nothing is offered where nothing can be opened.
            let shut = try arrange(row, Words(text: 9), opensMore: false)
            #expect(shut == whole)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theWordsOfATallPictureStandBesideIt() async throws {
        try await withCard(.post, pictures: [Self.tall]) { _, row in
            let short = try arrange(row, Words(text: 1))
            let tile = try #require(short.places[.media])
            let text = try #require(short.places[.text])
            #expect(tile.origin == .zero && text.minX == tile.maxX + 10 && text.maxX == 300)
            #expect(short.places[.more] == nil)
            // The card is as high as the tile, and the address goes under both.
            #expect(short.places[.address]?.minY == tile.maxY + 6)
            #expect(short.places[.address]?.minX == 0)

            // Whole lines, and all that is offered stays beside the tile.
            let long = try arrange(row, Words(text: 40))
            let cut = try #require(long.places[.text])
            #expect(cut.height.truncatingRemainder(dividingBy: 20) == 0 && cut.height >= 100)
            #expect(long.places[.more] != nil && long.size == short.size)
            let beside = long.places.filter { $0.key != .address && $0.key != .media }
            #expect(beside.values.allSatisfy { $0.maxY <= tile.maxY && $0.minX > tile.maxX })
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func wordsThatNeedTheWidthGoOverTheTile() async throws {
        try await withCard(.post, pictures: [Self.tall]) { _, row in
            for arrangement in [
                try arrange(row, Words(text: 1), width: 260),
                try arrange(row, Words(text: 1), narrowestWords: 240),
            ] {
                let tile = try #require(arrangement.places[.media])
                let text = try #require(arrangement.places[.text])
                #expect(text.minX == 0 && tile.minX == 0 && tile.minY == text.maxY + 6)
                #expect(tile.width == 180)
            }
        }
        try await withCard(.article, pictures: [Self.tall]) { _, row in
            let short = try arrange(row, Words(text: 1))
            #expect(short.places[.title]?.minX != 0)
            let long = try arrange(row, Words(text: 1, title: 1))
            #expect(long.places[.title]?.minX == 0)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCardIsAsHighAsItsPartsAtAnyWidth() async throws {
        try await withCard(.page) { _, row in
            for width in [1, 60, 251.5, 480] as [CGFloat] {
                let arrangement = try arrange(row, Words(text: 1), width: width)
                #expect(arrangement.size.width == width)
                let lowest = arrangement.places.values.map(\.maxY).max()
                #expect(lowest == arrangement.size.height)
                #expect(arrangement.places.values.allSatisfy { $0.maxX <= width })
            }
        }
    }
}
