import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct PictureZoomTests {
    private let room = CGSize(width: 400, height: 800)

    @Test func aPictureOpensWholeAndASmallOneLarger() {
        let wide = PictureZoom(picture: CGSize(width: 4000, height: 2000), room: room)
        #expect(wide.fitted == CGSize(width: 400, height: 200))
        let small = PictureZoom(picture: CGSize(width: 10, height: 40), room: room)
        #expect(small.fitted == CGSize(width: 200, height: 800))
    }

    @Test func aDoubleTapFillsTheRoomWithinLimits() {
        #expect(PictureZoom(picture: CGSize(width: 3, height: 2), room: room).closer == 3)
        // It fits the room already, and would not change.
        #expect(PictureZoom(picture: CGSize(width: 1, height: 2), room: room).closer == 2)
        #expect(PictureZoom(picture: CGSize(width: 9000, height: 1), room: room).closer == 5)
    }

    @Test func nothingToShowAndNowhereToShowItIsNoCrash() {
        #expect(PictureZoom(picture: .zero, room: room).fitted == CGSize(width: 400, height: 400))
        let nowhere = PictureZoom(picture: CGSize(width: 3, height: 2), room: .zero)
        #expect(nowhere.fitted == .zero && nowhere.closer == 1)
    }

    /// The server's small copy of 4032 × 3024 has 384 × 288, that of 4000 × 2667 has 384 × 256.
    @Test func aSharperVersionKeepsTheZoomAndAnotherShapeDoesNot() {
        let small = PictureZoom(picture: CGSize(width: 384, height: 255), room: room)
        #expect(small.holds(CGSize(width: 4000, height: 2667), in: room))
        #expect(!small.holds(CGSize(width: 2667, height: 4000), in: room))
        #expect(!small.holds(CGSize(width: 384, height: 255), in: CGSize(width: 800, height: 400)))
    }

    @Test func aDoubleTapGoesToWhereTheFingerIs() {
        let zoom = PictureZoom(picture: CGSize(width: 1, height: 1), room: room)
        #expect(zoom.closer == 2)
        let area = zoom.area(around: CGPoint(x: 100, y: 300))
        #expect(area == CGRect(x: 0, y: 100, width: 200, height: 400))
    }

    @Test func thePictureComesFromWhereTheRowDrawsIt() {
        let zoom = PictureZoom(picture: CGSize(width: 2, height: 1), room: room)
        // A square cell, which cuts off the sides of a wide picture.
        let start = zoom.covering(CGRect(x: 100, y: 500, width: 100, height: 100))
        #expect(start.scale == 0.5 && start.moved == CGSize(width: -50, height: 150))
        let nowhere = PictureZoom(picture: .zero, room: .zero)
        #expect(nowhere.covering(CGRect(x: 0, y: 0, width: 9, height: 9)).scale == 1)
    }

    @Test func aHugePictureIsDecodedToWhatMemoryAllows() {
        #expect(PictureZoom.sharpestSide(of: .shape(widthPx: 384, heightPx: 384)) == 4000)
        #expect(PictureZoom.sharpestSide(of: .exact(widthPx: 100, heightPx: 400)) == 8000)
        #expect(PictureZoom.sharpestSide(of: .unknown) == 4000)
    }

    @Test func onlyAPullDownOnAWholePictureBeginsToClose() {
        #expect(PictureDrag.begins(speed: CGPoint(x: 10, y: 300), zoom: 1))
        #expect(!PictureDrag.begins(speed: CGPoint(x: -300, y: 200), zoom: 1))
        #expect(!PictureDrag.begins(speed: CGPoint(x: 0, y: -300), zoom: 1))
        #expect(!PictureDrag.begins(speed: CGPoint(x: 0, y: 300), zoom: 1.5))
    }

    @Test func aPullClosesWhenItIsFarOrFastAndNotTakenBack() {
        func drag(_ height: CGFloat) -> PictureDrag {
            PictureDrag(moved: CGSize(width: 0, height: height))
        }
        #expect(drag(200).closes(speed: 0) && !drag(80).closes(speed: 0))
        #expect(drag(30).closes(speed: 900) && !drag(-30).closes(speed: 900))
        #expect(!drag(200).closes(speed: -300))
        #expect(drag(0).cover == 1 && drag(-50).cover == 1 && drag(200).cover == 0.5)
        #expect(drag(900).cover == 0)
    }
}
