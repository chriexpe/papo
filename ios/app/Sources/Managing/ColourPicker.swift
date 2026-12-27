//! Any colour, picked with Apple's own picker: a grid, a spectrum, sliders and the colours that the person
//! keeps. SwiftUI's `ColorPicker` is the same without saying when it closes.

import PapoFFI
import SwiftUI
import UIKit

/// What is picked while the picker is open.
@Observable
final class ColourPicking: NSObject, UIColorPickerViewControllerDelegate {
    var isOpen = false
    /// Nil until the person touches a colour.
    private(set) var picked: FfiRgb?
    /// What the picker opens with.
    private(set) var first: FfiRgb?

    func open(with colour: FfiRgb?) {
        first = colour
        picked = nil
        isOpen = true
    }

    func colorPickerViewController(
        _ viewController: UIColorPickerViewController, didSelect color: UIColor,
        continuously: Bool
    ) {
        picked = FfiRgb(color)
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        isOpen = false
    }
}

extension View {
    /// `picked` gets the last colour when the picker closes, in whatever way. Every step on the way there
    /// would be too many for what asks a server.
    func picksColour(
        with picking: ColourPicking, picked: @escaping (FfiRgb) -> Void
    ) -> some View {
        modifier(PicksColour(picking: picking, picked: picked))
    }
}

private struct PicksColour: ViewModifier {
    let picking: ColourPicking
    let picked: (FfiRgb) -> Void

    func body(content: Content) -> some View {
        @Bindable var picking = picking
        return content.sheet(isPresented: $picking.isOpen, onDismiss: finish) {
            ColourPicker(picking: picking)
                .ignoresSafeArea()
                .presentationDetents([.medium, .large])
        }
    }

    private func finish() {
        if let colour = picking.picked { picked(colour) }
    }
}

private struct ColourPicker: UIViewControllerRepresentable {
    let picking: ColourPicking

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        if let first = picking.first { picker.selectedColor = UIColor(Color(first)) }
        picker.delegate = picking
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {}
}

extension FfiRgb {
    /// The nearest one that a server can keep, or nil for a colour that is no mixture, as a pattern.
    fileprivate init?(_ colour: UIColor) {
        var (red, green, blue) = (CGFloat.zero, CGFloat.zero, CGFloat.zero)
        guard colour.getRed(&red, green: &green, blue: &blue, alpha: nil) else { return nil }
        // Screens show more colours than sRGB has, whose parts are then outside of 0 to 1.
        func byte(_ part: CGFloat) -> UInt8 { UInt8((min(max(part, 0), 1) * 255).rounded()) }
        self.init(red: byte(red), green: byte(green), blue: byte(blue))
    }
}
