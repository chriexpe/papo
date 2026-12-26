//! Where a picture can come from, as the entries of a menu.

import SwiftUI

struct PictureSources: View {
    let picking: PicturePicking
    let use: PictureUse

    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            picking.openPhotos(for: use)
        } label: {
            Label("Photos", image: "image")
        }
        Button {
            picking.openFiles(for: use)
        } label: {
            Label("File", image: "file")
        }
        if CameraCapture.isAvailable {
            Button {
                picking.openCamera(for: use, outcomes: model.outcomes)
            } label: {
                Label("Camera", image: "camera")
            }
        }
    }
}
