//! Brings a colour that someone chose, for a role or a link's card, to one that can be read on
//! Papo's own. The hue stays and only the lightness moves, as on the desktop.

import Foundation
public import PapoFFI

extension FfiRgb {
    /// The nearest lightness at which it keeps `contrast` (WCAG) on every one of `backgrounds`:
    /// lighter on dark ones, darker on light ones. It stops at white or black.
    public func readable(on backgrounds: [FfiRgb], contrast: Double) -> FfiRgb {
        let luminances = backgrounds.map(\.linear.luminance)
        guard let darkest = luminances.min(), let lightest = luminances.max() else { return self }
        // Where white and black are equally far away.
        let goesLighter = (darkest + lightest) / 2 < 0.179
        let lab = Oklab(linear)
        var candidate = self
        var lightness = lab.lightness
        while !luminances.allSatisfy({ candidate.linear.contrast(to: $0) >= contrast }) {
            lightness += goesLighter ? 0.01 : -0.01
            guard (0...1).contains(lightness) else {
                return goesLighter
                    ? FfiRgb(red: 255, green: 255, blue: 255) : FfiRgb(red: 0, green: 0, blue: 0)
            }
            candidate = FfiRgb(lab.shown(at: lightness))
        }
        return candidate
    }

    fileprivate init(_ colour: LinearRgb) {
        self.init(
            red: colour.red.encodedByte, green: colour.green.encodedByte,
            blue: colour.blue.encodedByte)
    }

    fileprivate var linear: LinearRgb {
        LinearRgb(
            red: .init(encoded: red), green: .init(encoded: green), blue: .init(encoded: blue))
    }
}

/// Amounts of light, from 0 to 1.
private struct LinearRgb {
    var red: Double
    var green: Double
    var blue: Double

    var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    var isShowable: Bool {
        [red, green, blue].allSatisfy { (-0.0001...1.0001).contains($0) }
    }

    func contrast(to other: Double) -> Double {
        (max(luminance, other) + 0.05) / (min(luminance, other) + 0.05)
    }
}

/// Björn Ottosson's Oklab: colours of one lightness look equally light, whatever their hue.
private struct Oklab {
    let lightness: Double
    private let a: Double
    private let b: Double

    init(_ colour: LinearRgb) {
        let long = cbrt(
            0.4122214708 * colour.red + 0.5363325363 * colour.green + 0.0514459929 * colour.blue)
        let medium = cbrt(
            0.2119034982 * colour.red + 0.6806995451 * colour.green + 0.1073969566 * colour.blue)
        let short = cbrt(
            0.0883024619 * colour.red + 0.2817188376 * colour.green + 0.6299787005 * colour.blue)
        lightness = 0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short
        a = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short
        b = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
    }

    /// The same hue at another lightness, as strong as a screen can show it there.
    func shown(at lightness: Double) -> LinearRgb {
        for strength in stride(from: 1.0, to: 0, by: -0.05) {
            let colour = linear(at: lightness, strength: strength)
            if colour.isShowable { return colour }
        }
        return linear(at: lightness, strength: 0)
    }

    private func linear(at lightness: Double, strength: Double) -> LinearRgb {
        let (a, b) = (a * strength, b * strength)
        let long = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let medium = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let short = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return LinearRgb(
            red: 4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
            green: -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
            blue: -0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short)
    }
}

extension Double {
    /// A channel as sRGB writes it, as an amount of light.
    fileprivate init(encoded byte: UInt8) {
        let value = Double(byte) / 255
        self = value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    fileprivate var encodedByte: UInt8 {
        let light = min(max(self, 0), 1)
        let value = light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055
        return UInt8((value * 255).rounded())
    }
}
