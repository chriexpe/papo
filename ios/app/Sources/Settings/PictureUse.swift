//! What a picture is chosen for: the frame it is cut in, and who gets it then.

import PapoModel
import SwiftUI

struct PictureUse {
    let name: String
    /// The width for each of its height.
    let shape: Double
    /// Those that everybody sees, of a frame of this width.
    let cornerRadius: (CGFloat) -> CGFloat
    /// Whether a picture is taken as it is, without being cut.
    var staysWhole: (ChosenPicture) -> Bool = { _ in false }
    /// Gets it as the person cut it.
    let save: (PictureEditing.Opened) -> Void
}
