import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct PictureCropTests {
    private func area(_ x: UInt32, _ y: UInt32, _ width: UInt32, _ height: UInt32) -> FfiCropRect {
        FfiCropRect(x: x, y: y, width: width, height: height)
    }

    @Test func aPictureBeginsWithAsMuchOfItsMiddleAsFits() {
        #expect(
            PictureCrop(width: 400, height: 200, form: .fixed(1)).area == area(100, 0, 200, 200))
        #expect(
            PictureCrop(width: 200, height: 400, form: .fixed(1)).area == area(0, 100, 200, 200))
        #expect(
            PictureCrop(width: 600, height: 600, form: .fixed(3)).area == area(0, 200, 600, 200))
        #expect(
            PictureCrop(width: 900, height: 100, form: .fixed(3)).area == area(300, 0, 300, 100))
    }

    @Test func aFingerMovesThePictureAsFarAsItWent() {
        var crop = PictureCrop(width: 400, height: 200, form: .fixed(1))
        // The frame is 100 points wide and shows 200 pixels.
        crop.move(by: CGSize(width: 20, height: 0), inFrameOfWidth: 100)
        #expect(crop.area == area(60, 0, 200, 200))
        #expect(crop.placement(inFrameOfWidth: 100).moved == CGSize(width: 20, height: 0))
        #expect(crop.placement(inFrameOfWidth: 100).size == CGSize(width: 200, height: 100))
    }

    @Test func thePictureNeverLeavesAnyOfTheFrameEmpty() {
        var crop = PictureCrop(width: 400, height: 200, form: .fixed(1))
        crop.move(by: CGSize(width: 9000, height: 9000), inFrameOfWidth: 100)
        #expect(crop.area == area(0, 0, 200, 200))
        crop.move(by: CGSize(width: -9000, height: -9000), inFrameOfWidth: 100)
        #expect(crop.area == area(200, 0, 200, 200))
        // At the edge, as far from it as the smaller part allows.
        crop.zoom(to: 2)
        #expect(crop.area == area(250, 50, 100, 100))
        crop.move(by: CGSize(width: -9000, height: -9000), inFrameOfWidth: 100)
        crop.zoom(to: 1)
        #expect(crop.area == area(200, 0, 200, 200))
    }

    @Test func aPictureGrowsToFourTimesAndNoSmallerThanTheFrame() {
        var crop = PictureCrop(width: 400, height: 400, form: .fixed(1))
        crop.zoom(to: 9)
        #expect(crop.zoom == 4 && crop.area == area(150, 150, 100, 100))
        crop.zoom(to: 0.1)
        #expect(crop.zoom == 1 && crop.area == area(0, 0, 400, 400))
    }

    @Test func whatLiesBetweenTwoFingersStaysThere() {
        var crop = PictureCrop(width: 400, height: 400, form: .fixed(1))
        // The upper left corner of a frame of 100 points.
        crop.zoom(to: 2, around: CGPoint(x: -50, y: -50), inFrameOfWidth: 100)
        #expect(crop.area == area(0, 0, 200, 200))
        crop.zoom(to: 4, around: CGPoint(x: 50, y: 50), inFrameOfWidth: 100)
        #expect(crop.area == area(100, 100, 100, 100))
    }

    @Test func aTurnIsClockwiseAndKeepsWhatIsInTheMiddle() {
        var crop = PictureCrop(width: 400, height: 200, form: .fixed(1))
        crop.zoom(to: 2)
        // To the upper left corner of the picture, which is its upper right one after the turn.
        crop.move(by: CGSize(width: 900, height: 900), inFrameOfWidth: 100)
        #expect(crop.area == area(0, 0, 100, 100))
        crop.turn()
        #expect(crop.quarterTurns == 1 && crop.area == area(100, 0, 100, 100))
        crop.turn()
        #expect(crop.quarterTurns == 2 && crop.area == area(300, 100, 100, 100))
        crop.turn()
        #expect(crop.quarterTurns == 3 && crop.area == area(0, 300, 100, 100))
        crop.turn()
        #expect(crop.quarterTurns == 0 && crop.area == area(0, 0, 100, 100))
    }

    @Test func aTurnedPictureIsDrawnFromItsOwnSides() {
        var crop = PictureCrop(width: 600, height: 300, form: .fixed(3))
        crop.turn()
        // It is 300 wide now, all of which is in the frame.
        #expect(crop.area == area(0, 250, 300, 100))
        #expect(crop.placement(inFrameOfWidth: 150).size == CGSize(width: 300, height: 150))
        #expect(crop.placement(inFrameOfWidth: 150).moved == .zero)
    }

    @Test(arguments: [
        (1, 1, 3.0), (1, 5000, 3), (5000, 1, 1), (0, 0, 1), (101, 34, 3), (1001, 333, 3), (7, 3, 1),
    ])
    func whatIsCutOutIsNeverOutsideThePicture(width: Int, height: Int, shape: Double) {
        var crop = PictureCrop(width: width, height: height, form: .fixed(shape))
        for step in 0..<40 {
            let way = CGSize(width: (step * 37) % 90 - 45, height: (step * 53) % 90 - 45)
            crop.move(by: way, inFrameOfWidth: 100)
            crop.zoom(to: 1 + Double((step * 7) % 31) / 10, around: CGPoint(x: way.width, y: 9))
            if step % 5 == 0 { crop.turn() }
            let area = crop.area
            let isUpright = crop.quarterTurns.isMultiple(of: 2)
            let sides = [max(width, 1), max(height, 1)].map(UInt32.init)
            #expect(area.width > 0 && area.x + area.width <= sides[isUpright ? 0 : 1])
            #expect(area.height > 0 && area.y + area.height <= sides[isUpright ? 1 : 0])
        }
    }

    // MARK: Shapes

    private func pulled(
        _ corner: CropCorner, _ width: Double, _ height: Double, in crop: PictureCrop
    ) -> PictureCrop {
        var crop = crop
        crop.pull(corner, by: CGSize(width: width, height: height), inFrameOfWidth: 100)
        return crop
    }

    @Test func aFrameInThePicturesOwnShapeTurnsWithIt() {
        var crop = PictureCrop(width: 400, height: 200, cut: nil)
        #expect(crop.shape == 2 && crop.cut == nil)
        crop.turn()
        #expect(crop.shape == 0.5 && crop.area == area(0, 0, 200, 400))
        #expect(crop.cut == PictureCut(quarterTurns: 1, area: nil))
        crop.take(.wide)
        crop.turn()
        #expect(crop.shape == 16.0 / 9)
    }

    @Test func anotherShapeKeepsTheMiddle() {
        var crop = PictureCrop(width: 400, height: 200, cut: nil)
        crop.zoom(to: 2)
        crop.move(by: CGSize(width: 100, height: 0), inFrameOfWidth: 100)
        #expect(crop.area == area(0, 50, 200, 100))
        crop.take(.square)
        #expect(crop.area == area(50, 50, 100, 100))
        crop.take(.original)
        #expect(crop.area == area(0, 50, 200, 100))
        crop.take(.free)
        #expect(crop.area == area(0, 50, 200, 100))
    }

    @Test func aCornerOfAFreeFrameMovesAndTheOthersStay() {
        var crop = PictureCrop(width: 400, height: 200, cut: nil)
        crop.take(.free)
        // Four pixels for each point.
        #expect(pulled(.upperLeft, 25, 10, in: crop).area == area(100, 40, 300, 160))
        #expect(pulled(.lowerRight, -25, -10, in: crop).area == area(0, 0, 300, 160))
        #expect(pulled(.upperRight, -50, 10, in: crop).area == area(0, 40, 200, 160))
        #expect(pulled(.lowerLeft, 50, -10, in: crop).area == area(200, 0, 200, 160))
        #expect(
            crop.pulled(
                .upperLeft, by: CGSize(width: 25, height: 10), inFrameOfWidth: 100)
                == CGRect(x: 25, y: 10, width: 75, height: 40))
    }

    @Test func aPulledFrameStaysOnThePictureAndCanAlwaysBeHeld() {
        var crop = PictureCrop(width: 600, height: 600, cut: nil)
        crop.take(.free)
        #expect(pulled(.lowerRight, 900, 900, in: crop).area == area(0, 0, 600, 600))
        let smallest = pulled(.lowerRight, -900, -900, in: crop)
        #expect(smallest.area == area(0, 0, 100, 100) && smallest.zoom == 6)
        // It grows again over what it had left out.
        #expect(pulled(.lowerRight, 200, 100, in: smallest).area == area(0, 0, 300, 200))
        // A narrow one is not enlarged more than another.
        let strip = pulled(.lowerRight, 0, -900, in: crop)
        #expect(strip.area == area(0, 0, 600, 100) && strip.zoom == 1)
    }

    @Test(arguments: [CropShape.original, .free, .square, .wide])
    func aCutCanBeChangedAgain(form: CropShape) {
        var crop = PictureCrop(width: 1001, height: 750, cut: nil)
        crop.turn()
        crop.take(form)
        crop.zoom(to: 2.5)
        crop.move(by: CGSize(width: 12, height: -30), inFrameOfWidth: 100)
        if form == .free { crop = pulled(.upperLeft, 40, 3, in: crop) }
        let again = PictureCrop(width: 1001, height: 750, cut: crop.cut)
        #expect(again.cut == crop.cut && again.form == form)
        #expect(abs(again.zoom - crop.zoom) < 0.05)
    }

    @Test func aCutOfAnotherPictureIsLeftOut() {
        let cut = PictureCut(quarterTurns: 0, area: area(300, 0, 200, 100))
        let crop = PictureCrop(width: 400, height: 200, cut: cut)
        #expect(crop.cut == nil && crop.form == .original)
    }
}
