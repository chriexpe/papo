//! Apple's camera over the whole screen, for one photo that goes into the message being written.

import AVFoundation
import PapoModel
import SwiftUI

/// Whether the camera shows, and what it answers to: Apple's page does not hold on to that itself.
@Observable
final class CameraCapture: NSObject {
    /// False in the Simulator, which has none.
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var isOpen = false
    @ObservationIgnored private var composer: Composer?

    /// iOS asks the person once whether Papo may use the camera. After a no only its Settings help.
    func open(for composer: Composer, outcomes: Outcomes) async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            outcomes.reportRefusal(String(localized: "Papo can’t use the camera."))
            return
        }
        self.composer = composer
        isOpen = true
    }
}

extension CameraCapture: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        if let photo = info[.originalImage] as? UIImage { composer?.attach(photo) }
        isOpen = false
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { isOpen = false }
}

extension View {
    func camera(_ isOpen: Binding<Bool>, answering capture: CameraCapture) -> some View {
        fullScreenCover(isPresented: isOpen) {
            CameraPage(capture: capture).ignoresSafeArea()
        }
    }
}

private struct CameraPage: UIViewControllerRepresentable {
    let capture: CameraCapture

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        // Photos only, unless it is told otherwise.
        camera.sourceType = .camera
        camera.delegate = capture
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}
}

extension Composer {
    /// Nobody named the photo, and it says nothing of where or with what it was taken.
    fileprivate func attach(_ photo: UIImage) {
        let name = String(localized: "Photo") + ".jpg"
        attach(name: name) {
            guard let bytes = photo.jpegData(compressionQuality: 0.9) else {
                throw CocoaError(.fileWriteUnknown)
            }
            return PickedFile(name: name, bytes: bytes)
        }
    }
}
