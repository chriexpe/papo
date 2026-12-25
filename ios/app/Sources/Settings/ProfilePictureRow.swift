//! The row of the photo or of the banner, with a menu where there is more than one thing to do.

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
            Group {
                switch picture {
                case .photo:
                    Menu {
                        photoMenu
                    } label: {
                        label
                    }
                case .banner where profile?.bannerMedia != nil:
                    Menu {
                        bannerMenu
                    } label: {
                        label
                    }
                case .banner:
                    Button(action: openPhotos) { label }.buttonStyle(.plain)
                }
            }
            // The words of a menu's button are drawn as a link.
            .tint(.primary)
            .accessibilityIdentifier("profile-row")
        }
    }

    private var label: some View {
        ProfileRowLabel(
            setting: picture.setting, line: picture.setting.line, icon: "edit",
            isChanging: account.ownProfile.isChanging(picture.part))
    }

    private func openPhotos() { picking.openPhotos(for: picture) }

    private var photosButton: some View {
        Button(action: openPhotos) { Label("Photos", image: "image") }
    }

    @ViewBuilder private var photoMenu: some View {
        photosButton
        Button {
            picking.openFiles(for: picture)
        } label: {
            Label("File", image: "file")
        }
        if CameraCapture.isAvailable {
            Button {
                picking.openCamera(for: picture, outcomes: model.outcomes)
            } label: {
                Label("Camera", image: "camera")
            }
        }
    }

    @ViewBuilder private var bannerMenu: some View {
        photosButton
        Section {
            // At once: it is undone the way it was done.
            Button(role: .destructive) {
                saving.save(.noBanner, of: account, in: model)
            } label: {
                Label("Remove banner", image: "trash")
            }
        }
    }
}
