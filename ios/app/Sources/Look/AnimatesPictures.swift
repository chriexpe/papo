//! Whether GIFs and the server's emoji may move by themselves: as the person set it in Papo, and only
//! if iOS is not set to spare them of it. Where each one stands still besides is its own to say.

import PapoModel
import SwiftUI

@propertyWrapper struct AnimatesPictures: DynamicProperty {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityPlayAnimatedImages) private var playsImages
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var wrappedValue: Bool {
        model.settings.animatesPictures && playsImages && !reducesMotion
    }
}
