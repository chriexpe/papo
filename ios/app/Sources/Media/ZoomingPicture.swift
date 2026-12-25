//! One picture as large as its room, which two fingers or a double tap enlarge. Every touch on it is
//! heard here, because all of them depend on how far it is enlarged. UIKit's scroll view does the
//! zooming; SwiftUI has nothing like it.

import PapoModel
import SwiftUI

struct ZoomingPicture: UIViewRepresentable {
    struct Answers {
        /// A tap beside the picture.
        var tappedOutside: () -> Void = {}
        /// A finger pulls the whole picture away from its place, by so much.
        var pulled: (_ moved: CGSize) -> Void = { _ in }
        /// The finger that did let go, at this speed downwards in points a second.
        var letGo: (_ speed: CGFloat) -> Void = { _ in }
        /// Fingers or a double tap have enlarged it, or made it whole again.
        var zoomed: (_ isEnlarged: Bool) -> Void = { _ in }
    }

    /// Without one the room is empty, but hears touches all the same.
    let image: UIImage?
    let name: String
    /// Whether it is the one to see. Another one goes back to being whole.
    let isCurrent: Bool
    let answers: Answers

    func makeUIView(context: Context) -> ZoomingPictureView { ZoomingPictureView() }

    func updateUIView(_ view: ZoomingPictureView, context: Context) {
        view.answers = answers
        view.show(image, name: name)
        if !isCurrent { view.showWhole() }
    }
}

final class ZoomingPictureView: UIScrollView, UIScrollViewDelegate {
    var answers = ZoomingPicture.Answers()

    private let picture = UIImageView()
    private let pull = UIPanGestureRecognizer()
    /// How the picture lies in the room. Nil until there are both.
    private var fitting: PictureZoom?

    init() {
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = PictureZoom.most
        // The picture has the whole screen, whatever lies over it.
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        decelerationRate = .fast
        picture.accessibilityTraits = .image
        picture.accessibilityIdentifier = "viewer-picture"
        addSubview(picture)
        listen()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    private func listen() {
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        doubleTap.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.require(toFail: doubleTap)
        pull.addTarget(self, action: #selector(pulled))
        pull.maximumNumberOfTouches = 1
        for recognizer in [doubleTap, tap, pull] { addGestureRecognizer(recognizer) }
    }

    func show(_ image: UIImage?, name: String) {
        picture.accessibilityLabel = name
        picture.isAccessibilityElement = image != nil
        guard image !== picture.image else { return }
        picture.image = image
        setNeedsLayout()
    }

    func showWhole() {
        if zoomScale != 1 { setZoomScale(1, animated: false) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
        // In the middle as long as it is smaller than the room.
        picture.frame.origin = CGPoint(
            x: max(0, (bounds.width - picture.frame.width) / 2),
            y: max(0, (bounds.height - picture.frame.height) / 2))
    }

    /// Lays the whole picture into the room, unless it is there already in another version.
    private func fit() {
        guard let shape = picture.image?.size, bounds.width > 0, bounds.height > 0,
            fitting?.holds(shape, in: bounds.size) != true
        else { return }
        let fitting = PictureZoom(picture: shape, room: bounds.size)
        self.fitting = fitting
        // Before the frame, which has no meaning while the picture is enlarged.
        showWhole()
        picture.frame = CGRect(origin: .zero, size: fitting.fitted)
        contentSize = fitting.fitted
    }

    // MARK: - Touches

    /// UIKit asks the view of a recognizer, also this one's own scrolling and zooming.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === pull else { return super.gestureRecognizerShouldBegin(recognizer) }
        return PictureDrag.begins(speed: pull.velocity(in: window), zoom: zoomScale)
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        if !picture.frame.contains(tap.location(in: self)) { answers.tappedOutside() }
    }

    @objc private func tappedTwice(_ tap: UITapGestureRecognizer) {
        guard let fitting else { return }
        if zoomScale > 1 {
            setZoomScale(1, animated: true)
        } else {
            zoom(to: fitting.area(around: tap.location(in: picture)), animated: true)
        }
    }

    @objc private func pulled(_ pull: UIPanGestureRecognizer) {
        // Measured on the window, since this view goes along with the finger.
        switch pull.state {
        case .began, .changed:
            let moved = pull.translation(in: window)
            answers.pulled(CGSize(width: moved.x, height: moved.y))
        case .ended:
            answers.letGo(pull.velocity(in: window).y)
        case .cancelled, .failed:
            // As if the finger had gone back up.
            answers.letGo(-.infinity)
        default:
            break
        }
    }

    // MARK: - Zooming

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    /// Also after a double tap, once it has come to rest.
    func scrollViewDidEndZooming(
        _ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat
    ) {
        answers.zoomed(scale > 1)
    }
}
