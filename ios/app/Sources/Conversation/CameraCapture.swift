//! Apple's camera over everything else, for one photo that goes into the message being written.

import AVFoundation
import PapoModel
import SwiftUI

final class CameraCapture: NSObject {
    /// False in the Simulator, which has none.
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    /// While the camera is open. It does not hold on to who it answers.
    private static var current: CameraCapture?

    private let composer: Composer

    private init(for composer: Composer) {
        self.composer = composer
    }

    /// iOS asks the person once whether Papo may use the camera. After a no only its Settings help.
    static func open(for composer: Composer, outcomes: Outcomes) async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            outcomes.reportRefusal(String(localized: "Papo can’t use the camera."))
            return
        }
        guard let page = UIViewController.onTop else { return }
        let capture = CameraCapture(for: composer)
        let camera = UIImagePickerController()
        // Photos only, unless it is told otherwise.
        camera.sourceType = .camera
        camera.modalPresentationStyle = .fullScreen
        camera.delegate = capture
        current = capture
        page.present(camera, animated: true)
    }

    private func close(_ camera: UIImagePickerController) {
        camera.dismiss(animated: true)
        Self.current = nil
    }
}

extension CameraCapture: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        if let photo = info[.originalImage] as? UIImage { composer.attach(photo) }
        close(picker)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { close(picker) }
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
