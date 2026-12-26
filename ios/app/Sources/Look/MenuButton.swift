//! Apple's menu from a button in one of Papo's pills, opened past the pill and not over it.
//!
//! SwiftUI's `Menu` has no say in where it opens. UIKit asks a control for the point, but since
//! iOS 26 a `UIButton` lets its menu cover it and uses only the point's direction. A plain
//! `UIControl` is still taken at its word, so that is what lies over the label here.

import SwiftUI

struct MenuButton<Label: View>: View {
    let name: String
    /// What VoiceOver adds to the name.
    var hint: String?
    var identifier: String?
    /// The edge of the pill that the menu opens past. Without one, iOS chooses the place.
    var past: VerticalEdge?
    /// Made when the menu opens, so that nothing replaces it while it is open.
    let menu: () -> UIMenu
    /// What a tap does. The menu then opens when the button is held.
    var tap: (() -> Void)?
    @ViewBuilder let label: Label

    @Environment(\.pillHeight) private var pillHeight
    /// Where the button is in its pill.
    @State private var frame = CGRect.zero
    @State private var pressed = false

    private static var gap: CGFloat { 8 }

    var body: some View {
        label
            .opacity(pressed ? 0.5 : 1)
            .accessibilityHidden(true)
            .overlay {
                MenuOverlay(
                    name: name, hint: hint, identifier: identifier, attachment: attachment,
                    menu: menu, tap: tap, press: { pressed = $0 })
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(PillSpace.name))
            } action: { frame in
                self.frame = frame
            }
    }

    /// In the button's own coordinates: at the pill's leading edge, a gap past the chosen one.
    private var attachment: CGPoint? {
        past.map { edge in
            let distance = edge == .top ? -Self.gap : pillHeight + Self.gap
            return CGPoint(x: -frame.minX, y: distance - frame.minY)
        }
    }
}

/// The control itself, as large as the label it lies on.
private struct MenuOverlay: UIViewRepresentable {
    let name: String
    let hint: String?
    let identifier: String?
    let attachment: CGPoint?
    let menu: () -> UIMenu
    let tap: (() -> Void)?
    let press: (Bool) -> Void

    func makeUIView(context: Context) -> MenuControl { MenuControl() }

    func updateUIView(_ control: MenuControl, context: Context) {
        control.accessibilityLabel = name
        control.accessibilityHint = hint
        control.accessibilityIdentifier = identifier
        control.attachment = attachment
        control.menu = menu
        control.tap = tap
        control.press = press
        control.showsMenuAsPrimaryAction = tap == nil
        control.isEnabled = context.environment.isEnabled
        control.accessibilityTraits = control.isEnabled ? .button : [.button, .notEnabled]
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MenuControl, context: Context)
        -> CGSize?
    {
        proposal.replacingUnspecifiedDimensions()
    }
}

private final class MenuControl: UIControl {
    var attachment: CGPoint?
    var menu: (() -> UIMenu)?
    var tap: (() -> Void)?
    var press: ((Bool) -> Void)?

    init() {
        super.init(frame: .zero)
        isContextMenuInteractionEnabled = true
        isAccessibilityElement = true
        addAction(UIAction { [weak self] _ in self?.tap?() }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    override var isHighlighted: Bool {
        didSet {
            if isHighlighted != oldValue { press?(isHighlighted) }
        }
    }

    override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint {
        attachment ?? super.menuAttachmentPoint(for: configuration)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard isEnabled else { return nil }
        let menu = menu?()
        let configuration = UIContextMenuConfiguration(actionProvider: { _ in menu })
        configuration.preferredMenuElementOrder = .fixed
        return configuration
    }
}

/// Marks a pill, so that the menu buttons in it know where it ends.
private struct PillSpace: ViewModifier {
    nonisolated static let name = "pill"

    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.pillHeight, height)
            .coordinateSpace(.named(Self.name))
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                self.height = height
            }
    }
}

extension View {
    func menusOpenPastThis() -> some View { modifier(PillSpace()) }
}

private nonisolated struct PillHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    fileprivate nonisolated var pillHeight: CGFloat {
        get { self[PillHeightKey.self] }
        set { self[PillHeightKey.self] = newValue }
    }
}
