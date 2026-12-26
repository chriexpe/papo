//! Apple's own button for where the sound comes out: the iPhone, its speaker or headphones. iOS lets
//! no app open that list by itself, so the person presses the button.

import AVFoundation
import AVKit
import SwiftUI

struct OutputPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.tintColor = .label
        picker.accessibilityIdentifier = "call-output"
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {}
}

/// Where the sound comes out now, in iOS's own words.
@Observable
final class SoundOutput {
    private(set) var name: String?

    @ObservationIgnored private var news: (any NSObjectProtocol)?

    func startFollowing() {
        look()
        guard news == nil else { return }
        news = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func stopFollowing() {
        news.map(NotificationCenter.default.removeObserver)
        news = nil
    }

    private func look() {
        name = AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName
    }
}
