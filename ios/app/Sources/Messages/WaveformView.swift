//! The drawing of a sound, whose bars take the tint as far as it was heard, or where it is kept.

import PapoFFI
import PapoModel
import SwiftUI

struct WaveformView: View {
    /// Nil draws a flat line.
    let waveform: FfiWaveform?
    /// The part that takes the tint, from 0 to 1.
    let tinted: ClosedRange<Double>

    var body: some View {
        GeometryReader { room in
            let bars = Path { path in
                for frame in WaveformBars(waveform, in: room.size).frames {
                    path.addRoundedRect(in: frame, cornerSize: CGSize(width: 1, height: 1))
                }
            }
            bars.fill(Color.papoMuted.opacity(0.38))
            bars.fill(.tint)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: room.size.width * (tinted.upperBound - tinted.lowerBound))
                        .offset(x: room.size.width * tinted.lowerBound)
                }
        }
    }
}
