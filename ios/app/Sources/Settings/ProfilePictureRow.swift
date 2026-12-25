//! The row of the photo or of the banner: a menu of the places to take another one from.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfilePictureRow: View {
    let picture: ProfilePicture
    /// Nil until it was read.
    let profile: FfiProfileItem?
    let saving: ProfileSaving
    let picking: PicturePicking
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        ProfileRow(part: picture.part, saving: saving, account: account, profile: profile) {
            Menu {
                sources
                if picture == .banner, profile?.bannerMedia != nil { removal }
            } label: {
                ProfileRowLabel(
                    setting: picture.setting, line: picture.setting.line, icon: "edit",
                    isChanging: account.ownProfile.isChanging(picture.part))
            }
            // Its words are not links.
            .tint(.primary)
            .accessibilityIdentifier("profile-row")
        }
    }

    @ViewBuilder private var sources: some View {
        Button {
            picking.openPhotos(for: picture)
        } label: {
            Label("Photos", image: "image")
        }
        Button {
            picking.openFiles(for: picture)
        } label: {
            Label("File", image: "file")
        }
        if picture == .photo, CameraCapture.isAvailable {
            Button {
                picking.openCamera(for: picture, outcomes: model.outcomes)
            } label: {
                Label("Camera", image: "camera")
            }
        }
    }

    /// At once: it is undone the way it was done.
    private var removal: some View {
        Section {
            Button(role: .destructive) {
                saving.save(.noBanner, of: account, in: model)
            } label: {
                Label("Remove banner", image: "trash")
            }
        }
    }
}
