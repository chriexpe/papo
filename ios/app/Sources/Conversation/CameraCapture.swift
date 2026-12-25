//! Apple's camera over the whole screen, for one photo.

import AVFoundation
import PapoModel
import SwiftUI

/// Whether the camera shows, and what it answers to: Apple's page does not hold on to that itself.
@Observable
final class CameraCapture: NSObject {
    /// False in the Simulator, which has none.
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var isOpen = false
    @ObservationIgnored private var taken: ((UIImage) -> Void)?

    /// Hands the photo to `taken` if the person takes one. iOS asks them once whether Papo may use the
    /// camera. After a no only its Settings help.
    func open(outcomes: Outcomes, taken: @escaping (UIImage) -> Void) async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            outcomes.reportRefusal(String(localized: "Papo can’t use the camera."))
            return
        }
        self.taken = taken
        isOpen = true
    }

    private func close() {
        taken = nil
        isOpen = false
    }
}

extension CameraCapture: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        if let photo = info[.originalImage] as? UIImage { taken?(photo) }
        close()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { close() }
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

extension PickedFile {
    /// Nobody named a photo that was just taken.
    nonisolated static var photoName: String { String(localized: "Photo") + ".jpg" }

    /// The file says nothing of where or with what the photo was taken.
    nonisolated init(taken photo: UIImage) throws {
        guard let bytes = photo.jpegData(compressionQuality: 0.9) else {
            throw CocoaError(.fileWriteUnknown)
        }
        self.init(name: Self.photoName, bytes: bytes)
    }
}
