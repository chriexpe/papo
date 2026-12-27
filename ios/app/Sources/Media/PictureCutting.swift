//! A picture on the screen as it will be once the SDK cut it.

import PapoModel
import UIKit

extension UIImage {
    /// No larger than `maxPixels` on its longer side.
    func cut(as crop: PictureCrop, maxPixels: Double) -> UIImage {
        let area = CGSize(width: Double(crop.area.width), height: Double(crop.area.height))
        let scale = min(1, maxPixels / max(area.width, area.height))
        let size = CGSize(width: area.width * scale, height: area.height * scale)
        let place = crop.placement(inFrameOfWidth: size.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { drawing in
            let canvas = drawing.cgContext
            canvas.translateBy(
                x: size.width / 2 + place.moved.width, y: size.height / 2 + place.moved.height)
            canvas.rotate(by: Double(crop.quarterTurns) * .pi / 2)
            draw(
                in: CGRect(
                    x: -place.size.width / 2, y: -place.size.height / 2, width: place.size.width,
                    height: place.size.height))
        }
    }
}
