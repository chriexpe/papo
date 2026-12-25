//! Pictures that a journey draws for the loopback server, each in a colour and with a number to know it
//! by.

import PapoFFI
import UIKit

extension FfiProofPicture {
    static func drawn(
        _ number: Int, _ colour: UIColor, size: CGSize = CGSize(width: 600, height: 400),
        spoiler: Bool = false
    ) -> FfiProofPicture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bytes = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            colour.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            NSString(string: "\(number)").draw(
                at: CGPoint(x: 40, y: 20),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 280), .foregroundColor: UIColor.white,
                ])
        }
        return FfiProofPicture(
            name: "Picture \(number).png", mimeType: "image/png", widthPx: UInt32(size.width),
            heightPx: UInt32(size.height), spoiler: spoiler, bytes: bytes)
    }
}
