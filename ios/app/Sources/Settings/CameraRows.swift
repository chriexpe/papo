//! The camera in the settings of calls: what the others see of the person, and what stands behind them in
//! the picture. The camera opens only for a test that the person began.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI

struct CameraRows: View {
    /// Nil when the engine has no tests.
    let check: CameraCheck?

    @Environment(AppModel.self) private var model

    var body: some View {
        let backdrops = model.backdrops
        if let check { CameraTestRow(check: check) }
        if backdrops.isAvailable {
            VStack(alignment: .leading, spacing: 10) {
                SettingsLabel(.cameraBackdrop)
                BackdropGrid(backdrops: backdrops)
            }
            .settingsRow(.cameraBackdrop)
            if backdrops.chosen == .blur {
                SettingsSlider(
                    setting: .blurStrength, value: strength, range: 0...100, step: 5
                ) { (Double($0) / 100).formatted(.percent.precision(.fractionLength(0))) }
            }
            SettingsChoice(
                setting: .cameraQuality, value: quality, choices: [.light, .auto, .full]
            ) { $0.name }
        }
    }

    private var strength: Binding<UInt8> {
        Binding {
            model.backdrops.strength
        } set: {
            model.backdrops.blur(by: $0)
        }
    }

    private var quality: Binding<FfiCameraEffectQuality> {
        Binding {
            model.backdrops.quality
        } set: { quality in
            Task { await model.backdrops.setQuality(quality) }
        }
    }
}

/// During a call that has the camera, its picture shows here without a test.
private struct CameraTestRow: View {
    let check: CameraCheck

    @Environment(AppModel.self) private var model
    @State private var tested: CallPicture?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let picture = called ?? (check.isOn ? tested : nil) {
                CallPictureView(picture: picture, gravity: .resizeAspectFill)
                    // A person knows themselves from the mirror.
                    .scaleEffect(x: isMirrored ? -1 : 1)
                    .aspectRatio(shape(of: picture), contentMode: .fit)
                    .background(Color.papoTile)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: 200)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel("What others see")
                    .accessibilityIdentifier("camera-picture")
            }
            if called == nil {
                Button(action: toggle) {
                    SettingsLabel(
                        check.isOn ? String(localized: "Stop the test") : Setting.testsCamera.name,
                        line: Setting.testsCamera.line
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityIdentifier("test-camera")
            }
            if let line { FeedbackLineView(line: line) }
        }
        .settingsRow(.testsCamera)
        .onDisappear(perform: stop)
        .onChange(of: called == nil) { stop() }
    }

    private var called: CallPicture? {
        guard let own = model.call.people.people.first(where: \.isYou) else { return nil }
        return model.callPictures[FfiTileKey(userId: own.userId, kind: .camera)]
    }

    private var isMirrored: Bool {
        called == nil || model.call.settings?.cameraFacing == .front
    }

    private var line: FeedbackLine? {
        switch check.problem {
        case .refused:
            FeedbackLine(text: "Papo can’t use the camera.", action: .openSettings)
        case .busy: FeedbackLine(text: "Another app is using the camera.")
        case .unavailable: FeedbackLine(text: "The camera couldn’t start.")
        case nil: nil
        }
    }

    private func shape(of picture: CallPicture) -> CGFloat {
        guard let size = picture.size, size.height > 0 else { return 3 / 4 }
        return size.width / size.height
    }

    private func toggle() {
        guard !check.isOn else { return stop() }
        Task {
            await check.start {
                tested = CallPicture()
                return tested?.destination
            }
            if !check.isOn { close() }
        }
    }

    private func stop() {
        check.stop()
        close()
    }

    private func close() {
        tested?.close()
        tested = nil
    }
}

extension FfiCameraEffectQuality {
    fileprivate var name: String {
        switch self {
        case .auto: String(localized: "Automatic")
        case .light: String(localized: "Lighter")
        case .full: String(localized: "Full")
        }
    }
}
