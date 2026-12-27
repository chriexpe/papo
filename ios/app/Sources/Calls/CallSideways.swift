//! The call while the phone is held on its side: nothing but the pictures, with the faces of the others
//! and the call's buttons under them.

import PapoFFI
import PapoModel
import SwiftUI

struct CallSideways: View {
    let account: OpenAccount
    let place: CallPlace
    let stage: CallStage
    let open: (FfiCallPerson) -> Void
    let showAlone: (FfiTileKey) -> Void

    @State private var buttonsWidth: CGFloat = 200

    var body: some View {
        CallStageView(
            account: account, place: place, stage: stage, besideFaces: buttonsWidth + 12,
            open: open, showAlone: showAlone
        )
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 8) { CallPictureButtons(side: CallStage.facesHeight) }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { width in
                    buttonsWidth = width
                }
        }
        .padding(.vertical, 8)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

/// The call's buttons where a picture has the screen.
struct CallPictureButtons: View {
    let side: CGFloat

    var body: some View {
        Group {
            CallMicrophoneButton()
            CallCameraButton()
            CallTurnCameraButton { CallButtonFace(icon: "rotate") }
            CallShareButton()
            CallSoundButton { isOn in
                CallButtonFace(
                    icon: isOn ? "speaker" : "volume-off", kind: isOn ? .plain : .off)
            }
            CallLeaveButton()
        }
        .frame(width: side + 8, height: side)
    }
}
