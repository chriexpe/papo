//! Pictures made of numbers, for tests that look at what became of one.

import Foundation

struct PixelColour {
    var red: UInt8
    var green: UInt8
    var blue: UInt8

    static let grey = PixelColour(red: 128, green: 128, blue: 128)

    /// Another colour at every place, and the same one each time. No format makes much less of that.
    static func noise(_ x: Int, _ y: Int) -> PixelColour {
        var bits = UInt64(x * 73_856_093 ^ y * 19_349_663) &* 0x9E37_79B9_7F4A_7C15
        bits ^= bits >> 29
        bits = bits &* 0xBF58_476D_1CE4_E5B9
        return PixelColour(
            red: UInt8(truncatingIfNeeded: bits >> 40),
            green: UInt8(truncatingIfNeeded: bits >> 48),
            blue: UInt8(truncatingIfNeeded: bits >> 56))
    }
}

extension Data {
    /// A PNG of this many pixels, whose colours are asked for from the upper left corner on.
    static func png(
        width: Int, height: Int, colour: (_ x: Int, _ y: Int) -> PixelColour
    ) -> Data {
        var pixels: [UInt8] = []
        for y in 0..<height {
            // Each line says first how it was filtered: not at all.
            pixels.append(0)
            for x in 0..<width {
                let colour = colour(x, y)
                pixels += [colour.red, colour.green, colour.blue]
            }
        }
        // Eight bits for each of red, green and blue.
        let header = UInt32(width).bytes + UInt32(height).bytes + [8, 2, 0, 0, 0]
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            + chunk("IHDR", header) + chunk("IDAT", stored(pixels)) + chunk("IEND", [])
    }

    private static func chunk(_ name: String, _ content: [UInt8]) -> Data {
        let named = Array(name.utf8) + content
        return Data(UInt32(content.count).bytes + named + checksum(named).bytes)
    }

    /// The bytes as a zlib stream that does not compress them.
    private static func stored(_ bytes: [UInt8]) -> [UInt8] {
        let most = 65_535
        var stream: [UInt8] = [0x78, 0x01]
        for start in stride(from: 0, to: bytes.count, by: most) {
            let block = bytes[start..<Swift.min(start + most, bytes.count)]
            let length = UInt16(block.count)
            stream.append(start + most >= bytes.count ? 1 : 0)
            stream += [length, ~length].flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
            stream += block
        }
        var sums: (UInt32, UInt32) = (1, 0)
        for byte in bytes {
            sums.0 = (sums.0 + UInt32(byte)) % 65_521
            sums.1 = (sums.1 + sums.0) % 65_521
        }
        return stream + (sums.1 << 16 | sums.0).bytes
    }

    /// CRC-32, as PNG has it.
    private static func checksum(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~0) { sum, byte in
            (0..<8).reduce(sum ^ UInt32(byte)) { sum, _ in
                sum & 1 == 0 ? sum >> 1 : sum >> 1 ^ 0xEDB8_8320
            }
        }
    }
}

extension UInt32 {
    /// The highest first.
    fileprivate var bytes: [UInt8] {
        [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: self >> $0) }
    }
}
