//! The dot in the colour of a role, before its name.

import PapoFFI
import SwiftUI

struct RoleDot: View {
    /// Nil for a role without a colour of its own.
    let colour: FfiRgb?

    var body: some View {
        Circle()
            .fill(colour.map(Color.init(chosenMark:)) ?? .papoMuted)
            .frame(width: 10, height: 10)
            .accessibilityHidden(true)
    }
}
