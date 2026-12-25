//! A panel of glass that grows out of the composer, for what is put into a message without typing it.
//! It and the keyboard take turns in the same place, which `PanelRoom` works out. What is in it is
//! the caller's.

import PapoModel
import SwiftUI

@Observable
final class ComposerPanel {
    fileprivate var state = PanelRoom.Panel.closed

    var isOpen: Bool { state != .closed }
    /// Whether it lies on the messages.
    var isTall: Bool { state == .tall }

    fileprivate static let motion = Animation.smooth(duration: 0.35)

    func open() {
        withAnimation(Self.motion) { state = .low }
    }

    func close() {
        guard isOpen else { return }
        withAnimation(Self.motion) { state = .closed }
    }
}

extension View {
    /// Goes on the composer at the lower end of `page`. `content` gets what tells the panel that its
    /// search has the keyboard.
    func composerPanel(
        _ panel: ComposerPanel, on page: GeometryProxy, isWriting: FocusState<Bool>.Binding,
        name: LocalizedStringKey,
        @ViewBuilder content: @escaping (_ isSearching: FocusState<Bool>.Binding) -> some View
    ) -> some View {
        modifier(
            PanelOverComposer(
                panel: panel, pageHeight: page.size.height, inset: page.safeAreaInsets.bottom,
                isWriting: isWriting, name: name, inside: content))
    }
}

private struct PanelOverComposer<Inside: View>: ViewModifier {
    let panel: ComposerPanel
    let pageHeight: CGFloat
    /// What is below the page, with the keyboard in it.
    let inset: CGFloat
    let isWriting: FocusState<Bool>.Binding
    let name: LocalizedStringKey
    @ViewBuilder let inside: (FocusState<Bool>.Binding) -> Inside

    @FocusState private var isSearching: Bool
    /// The least that was below the page, which is what there is without a keyboard.
    @State private var leastInset = CGFloat.infinity
    @State private var composerHeight: CGFloat = 0
    /// Kept for good, so that only the first panel of all may be a little higher or lower than the
    /// keyboard.
    @AppStorage("keyboardLift") private var usualKeyboard = Double(PanelRoom.assumedKeyboard)
    /// The panel has something in it, also while it closes.
    @State private var isFilled = false

    /// How far the keyboard lifts the composer.
    private var keyboard: CGFloat { max(0, inset - min(inset, leastInset)) }

    /// Worked out anew from the keyboard in every layout, never kept: what is kept would follow a
    /// frame later, and the messages would jump.
    private var room: PanelRoom {
        PanelRoom(
            panel.state, keyboard: keyboard, usualKeyboard: usualKeyboard,
            forMessage: isWriting.wrappedValue)
    }

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: room.reserved)
                .overlay(alignment: .bottom) { glass }
            content.onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                composerHeight = height
            }
        }
        .onChange(of: inset, initial: true) { leastInset = min(leastInset, inset) }
        .onChange(of: keyboard) {
            if isWriting.wrappedValue, PanelRoom.isKeyboard(keyboard) {
                usualKeyboard = keyboard
            }
        }
        .onChange(of: isSearching) {
            if isSearching { withAnimation(ComposerPanel.motion) { panel.state = .tall } }
        }
        .onChange(of: panel.isOpen) { _, isOpen in
            if !isOpen { isSearching = false }
        }
        // The keyboard takes the panel's place, and there is nothing left of the panel then.
        .onChange(of: isWriting.wrappedValue && keyboard > 0) { _, isTyping in
            if isTyping { panel.state = .closed }
        }
        .task(id: panel.isOpen && isWriting.wrappedValue) { await closeWithoutKeyboard() }
        .task(id: panel.isOpen) { await fill() }
    }

    /// Always there, as high as nothing while it is closed: what comes new has no size to grow from.
    private var glass: some View {
        let height = room.height(free: pageHeight - composerHeight)
        return ZStack {
            if panel.isOpen || isFilled { inside($isSearching) }
        }
        // What is in it does not shrink with it, or it would be empty before it is gone.
        .frame(height: max(height, room.lowHeight), alignment: .top)
        .frame(height: height, alignment: .top)
        .frame(maxWidth: .infinity)
        .clipShape(shape)
        .glassEffect(.regular, in: shape)
        // Or a tap between two buttons would go to the messages behind it.
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .accessibilityAction(.escape) { panel.close() }
        .accessibilityHidden(!panel.isOpen)
        .opacity(panel.isOpen || isFilled ? 1 : 0)
        .padding(.horizontal, 12)
        // The composer leaves the other half.
        .padding(.bottom, PanelRoom.gap / 2)
        // The field can take the focus from the search, and the keyboard stays where it is then.
        .animation(ComposerPanel.motion, value: isWriting.wrappedValue)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    /// With a hardware keyboard none comes to take the panel's place.
    private func closeWithoutKeyboard() async {
        guard panel.isOpen, isWriting.wrappedValue else { return }
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        panel.close()
    }

    private func fill() async {
        // Only once nobody sees it go.
        if !panel.isOpen {
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
        }
        isFilled = panel.isOpen
    }
}
