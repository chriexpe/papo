//! Turning and enlarging a picture behind its frame, for whom the fingers on `CropStage` do not serve.

import PapoModel
import SwiftUI

struct CropControls: View {
    @Binding var crop: PictureCrop

    var body: some View {
        HStack(spacing: 8) {
            IconButton("rotate", "Rotate") { crop.turn() }
                .accessibilityValue(Text(verbatim: "\(90 * Int(crop.quarterTurns))°"))
                .accessibilityIdentifier("rotate-picture")
            Slider(value: zoom, in: crop.zooms) { Text("Zoom") }
                .accessibilityValue(Text(verbatim: crop.zoomInWords))
                .accessibilityIdentifier("zoom-picture")
        }
    }

    private var zoom: Binding<Double> {
        Binding(get: { crop.zoom }, set: { crop.zoom(to: $0) })
    }
}

extension PictureCrop {
    var zoomInWords: String { zoom.formatted(.percent.precision(.fractionLength(0))) }
}
