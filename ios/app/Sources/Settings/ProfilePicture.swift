//! The two pictures that a person has on a server, and what is particular to each.

import PapoModel
import SwiftUI

enum ProfilePicture {
    case photo, banner

    /// The row that changes it.
    var setting: Setting {
        switch self {
        case .photo: .photo
        case .banner: .banner
        }
    }

    var part: ProfileChange.Part {
        switch self {
        case .photo: .photo
        case .banner: .banner
        }
    }

    /// The width for each of its height.
    private var shape: Double {
        switch self {
        case .photo: 1
        case .banner: 3
        }
    }

    /// Of the frame it is cut in, whose corners are those that everybody sees.
    private func cornerRadius(ofWidth width: CGFloat) -> CGFloat {
        switch self {
        case .photo: Tile.cornerRadius(ofSize: width)
        case .banner: ProfileCard.cornerRadius
        }
    }

    /// `save` gets what is asked of the server.
    func use(save: @escaping (ProfileChange) -> Void) -> PictureUse {
        PictureUse(name: setting.name, shape: shape, cornerRadius: cornerRadius) {
            save(change(to: $0.file, $0.crop))
        }
    }

    private func change(to picture: ChosenPicture, _ crop: PictureCrop) -> ProfileChange {
        switch self {
        case .photo: .photo(picture, crop)
        case .banner: .banner(picture, crop)
        }
    }
}
