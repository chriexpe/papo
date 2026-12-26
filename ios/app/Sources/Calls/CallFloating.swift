//! The call's picture in Apple's small window over other apps, from when the person leaves Papo until
//! they come back or close it. The call goes on in either case. Only somebody else's camera or screen
//! opens it.

import AVKit
import PapoFFI
import PapoModel
import SwiftUI

extension View {
    /// For the one view that every screen is in.
    func floatsCallPicture() -> some View { modifier(FloatsCallPicture()) }
}

private struct FloatsCallPicture: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var window = CallWindow()

    func body(content: Content) -> some View {
        let tile = model.call.videos.featured
        content
            .background { CallWindowSource(window: window) }
            .onChange(of: tile, initial: true) { _, tile in window.show(tile, of: model) }
            .onChange(of: tile.flatMap { model.callPictures.shapes[$0] }) { _, shape in
                window.take(shape: shape)
            }
            // Coming back through the app's icon need not close it.
            .onChange(of: phase) { _, phase in
                if phase == .active { window.close() }
            }
    }
}

/// What iOS lets the window grow out of. It covers what Papo covers.
private struct CallWindowSource: UIViewRepresentable {
    let window: CallWindow

    func makeUIView(context: Context) -> UIView { window.source }

    func updateUIView(_ view: UIView, context: Context) {}
}

private final class CallWindow: NSObject, AVPictureInPictureControllerDelegate {
    let source = UIView()

    private let page = AVPictureInPictureVideoCallViewController()
    private var controller: AVPictureInPictureController?
    private var content: UIHostingController<CallWindowPicture>?
    private var tile: FfiTileKey?
    private weak var model: AppModel?
    private var isOpen = false

    /// The one to show from now on. Without one there is no window.
    func show(_ tile: FfiTileKey?, of model: AppModel) {
        (self.tile, self.model) = (tile, model)
        if tile == nil {
            close()
            controller = nil
            // Nobody tells any more that it closed.
            empty()
        } else if controller == nil, AVPictureInPictureController.isPictureInPictureSupported() {
            let controller = AVPictureInPictureController(
                contentSource: .init(
                    activeVideoCallSourceView: source, contentViewController: page))
            controller.canStartPictureInPictureAutomaticallyFromInline = true
            controller.delegate = self
            self.controller = controller
            take(shape: tile.flatMap { model.callPictures.shapes[$0] })
        }
        if isOpen { fill() }
    }

    func close() { controller?.stopPictureInPicture() }

    /// `shape` is the width by the height of the picture.
    func take(shape: Double?) {
        let shape = shape ?? 16 / 9
        page.preferredContentSize =
            shape > 1
            ? CGSize(width: 1280, height: 1280 / shape) : CGSize(width: 1280 * shape, height: 1280)
    }

    private func fill() {
        guard let model else { return }
        model.call.videos.show(tile.map { [$0] } ?? [], in: self)
        let picture = CallWindowPicture(tile: tile, model: model)
        if let content {
            content.rootView = picture
        } else {
            let content = UIHostingController(rootView: picture)
            content.view.frame = page.view.bounds
            content.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            page.addChild(content)
            page.view.addSubview(content.view)
            content.didMove(toParent: page)
            self.content = content
        }
    }

    private func empty() {
        isOpen = false
        guard let model else { return }
        model.call.videos.show([], in: self)
        content?.rootView = CallWindowPicture(tile: nil, model: model)
    }

    // MARK: AVPictureInPictureControllerDelegate

    func pictureInPictureControllerWillStartPictureInPicture(
        _ controller: AVPictureInPictureController
    ) {
        isOpen = true
        fill()
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: any Error
    ) {
        empty()
    }

    func pictureInPictureControllerDidStopPictureInPicture(
        _ controller: AVPictureInPictureController
    ) {
        empty()
    }
}

private struct CallWindowPicture: View {
    /// Nil while the window is closed.
    let tile: FfiTileKey?
    let model: AppModel

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black
            if let tile {
                if let picture = model.callPictures[tile] {
                    CallPictureView(picture: picture, floats: true)
                }
                if let person = model.call.videos.person(of: tile, in: model.call.people) {
                    CallChip(words: tile.words(for: person), isSmall: true).padding(6)
                }
            }
        }
        .ignoresSafeArea()
    }
}
