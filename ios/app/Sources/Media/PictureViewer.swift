//! The pictures of one message or page over the whole screen: a swipe goes to the next one, and a pull down,
//! a tap beside the picture or the cross closes it. A picture comes from where its row draws it and
//! goes back there. What a finger does to a picture is `ZoomingPicture`'s.

import PapoFFI
import PapoModel
import SwiftUI

struct PictureViewer: View {
    /// What a tap in a row shows.
    struct Showing {
        let pictures: [MessageMedia]
        /// The place in `pictures` of the one to begin with.
        let first: Int
        /// That one as the row draws it. Nil where the row does not.
        let preview: UIImage?
        let place: ScreenPlace.Mark
        let covers: PictureCovers
        let account: OpenAccount
    }

    let showing: Showing
    /// Nothing around the viewer hands it on.
    let model: AppModel
    var close: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The place in `pictures` of the one to see. Nil only for SwiftUI.
    @State private var current: Int?
    @State private var drag = PictureDrag()
    @State private var isOpen = false
    /// Where the row draws the picture that comes or goes.
    @State private var frame: CGRect?

    init(showing: Showing, model: AppModel) {
        self.showing = showing
        self.model = model
        _current = State(initialValue: showing.first)
        _frame = State(initialValue: showing.place.frame)
    }

    var body: some View {
        ZStack {
            GeometryReader { screen in
                ZStack {
                    Color.black.opacity(isOpen ? drag.cover : 0)
                    pages(screen.size)
                }
            }
            .ignoresSafeArea()
            marks.opacity(isOpen && drag == PictureDrag() ? 1 : 0)
        }
        // The app's own ones lie under the viewer.
        .overlay { TalkButton() }
        .overlay(alignment: .top) { OutcomePill(outcomes: model.outcomes) }
        // Nothing can be meant for what is about to go.
        .allowsHitTesting(isOpen)
        .accessibilityAction(.escape, leave)
        .tint(.white)
        .environment(model)
        .onAppear { withAnimation(motion) { isOpen = true } }
    }

    /// The one to see.
    private var picture: MessageMedia { showing.pictures[current ?? showing.first] }

    private var motion: Animation { .smooth(duration: 0.25) }

    // MARK: - Pictures

    private func pages(_ screen: CGSize) -> some View {
        let lying = lying(in: screen)
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(showing.pictures.indices, id: \.self) { index in
                    let picture = showing.pictures[index]
                    ViewerPage(
                        picture: picture,
                        name: picture.name(at: index, of: showing.pictures.count),
                        isCurrent: index == current,
                        preview: index == showing.first ? showing.preview : nil,
                        account: showing.account, covers: showing.covers, room: screen,
                        answers: answers)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current, anchor: .center)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scaleEffect(lying.scale)
        .offset(lying.moved)
        .opacity(isOpen ? 1 : 0)
    }

    /// How the pictures lie on the screen: whole, under the finger that pulls them, or where the row
    /// draws the one that comes or goes.
    private func lying(in screen: CGSize) -> (scale: CGFloat, moved: CGSize) {
        guard !isOpen, !reducesMotion, let frame else { return (drag.scale, drag.moved) }
        return PictureZoom(picture: showing.preview?.size ?? screen, room: screen).covering(frame)
    }

    private var answers: ZoomingPicture.Answers {
        ZoomingPicture.Answers(
            tappedOutside: leave,
            pulled: { drag.moved = $0 },
            letGo: { speed in
                if drag.closes(speed: speed) {
                    leave()
                } else {
                    withAnimation(motion) { drag = PictureDrag() }
                }
            })
    }

    /// Another picture than the first fades away where it is: nobody knows where its row draws it.
    private func leave() {
        guard isOpen else { return }
        frame = current == showing.first ? showing.place.frame : nil
        withAnimation(motion) {
            isOpen = false
        } completion: {
            close()
        }
    }

    // MARK: - What lies over them

    private var marks: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewerButtons(
                picture: picture, isCovered: showing.covers.covered(picture) != nil,
                account: showing.account, close: leave
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
            Spacer(minLength: 0)
            caption
        }
        .padding(.horizontal, 12)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let caption = picture.caption {
                Text(verbatim: caption)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            if showing.pictures.count > 1 {
                Text("\((current ?? showing.first) + 1) of \(showing.pictures.count)")
                    .font(.caption)
                    .monospacedDigit()
            }
        }
        .foregroundStyle(.white)
        // Readable on a picture that reaches down here.
        .shadow(color: .black, radius: 4)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("viewer-caption")
        .allowsHitTesting(false)
    }
}

extension PictureViewer {
    /// Opens it over everything else.
    static func show(_ showing: Showing, model: AppModel) {
        guard let page = UIViewController.onTop else { return }
        // The keyboard would stay over the pictures.
        page.view.window?.endEditing(true)
        // Nobody would see where its sound comes from.
        model.video.pause()
        model.provider.pause()
        let viewer = UIHostingController(rootView: PictureViewer(showing: showing, model: model))
        // Asked of the page behind it, so that whatever lies over the viewer goes with it.
        viewer.rootView.close = { [weak page] in page?.dismiss(animated: false) }
        // The conversation shows again behind a picture that is pulled away.
        viewer.modalPresentationStyle = .overFullScreen
        viewer.modalPresentationCapturesStatusBarAppearance = true
        viewer.overrideUserInterfaceStyle = .dark
        viewer.view.backgroundColor = .clear
        // VoiceOver would go on to the conversation behind it.
        viewer.view.accessibilityViewIsModal = true
        // It comes in by itself.
        page.present(viewer, animated: false)
    }
}
