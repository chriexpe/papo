//! A panel of glass that grows out of the composer, for what is put into a message without typing it.
//! It and the keyboard take turns in the same place, which `PanelRoom` works out. What is in it is
//! the caller's.

import PapoModel
import SwiftUI

@Observable
final class ComposerPanel {
    fileprivate var state = PanelRoom.Panel.closed
    /// What it shows, of the things it has.
    var part = PickerPart.emoji

    var isOpen: Bool { state != .closed }
    /// Whether it lies on the messages.
    var isTall: Bool { state == .tall }

    fileprivate static let motion = Animation.smooth(duration: 0.35)

    /// Shows another part at once when it is open already, as high as it is.
    func open(at part: PickerPart) {
        self.part = part
        guard !isOpen else { return }
        withAnimation(Self.motion) { state = .low }
    }

    func close() {
        guard isOpen else { return }
        withAnimation(Self.motion) { state = .closed }
    }

    func resize(toTall isTall: Bool) { settle(isTall ? .tall : .low) }

    /// For what is in it, which a finger can pull at as well as at the panel's edge. A low panel that is
    /// pulled down closes.
    func pull(up isUp: Bool) { settle(isUp ? .tall : isTall ? .low : .closed) }

    fileprivate func settle(_ next: PanelRoom.Panel) {
        guard isOpen else { return }
        withAnimation(Self.motion) { state = next }
    }
}

extension View {
    /// Goes on the composer at the lower end of `page`. `content` gets what tells the panel that its
    /// search has the keyboard.
    func composerPanel(
        _ panel: ComposerPanel, on page: GeometryProxy, isWriting: Binding<Bool>,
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
    let isWriting: Binding<Bool>
    let name: LocalizedStringKey
    @ViewBuilder let inside: (FocusState<Bool>.Binding) -> Inside

    @FocusState private var isSearching: Bool
    /// How far a finger has pulled the edge up. Nothing again when iOS takes the finger away.
    @GestureState(resetTransaction: Transaction(animation: ComposerPanel.motion))
    private var pulled: CGFloat = 0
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
        .task(id: keyboard) { await noteKeyboard() }
        .onChange(of: isSearching) {
            if isSearching { panel.resize(toTall: true) }
        }
        .onChange(of: panel.isTall) { _, isTall in
            if !isTall { isSearching = false }
        }
        // The keyboard takes the panel's place, and there is nothing left of the panel then.
        .onChange(of: isWriting.wrappedValue && keyboard > 0) { _, isTyping in
            if isTyping { panel.state = .closed }
        }
        // The composer goes while a conversation is closed. A panel that stayed open would come back
        // with it, and until then a tall one would pass for lying on the messages.
        .onDisappear { panel.close() }
        .task(id: panel.isOpen && isWriting.wrappedValue) { await closeWithoutKeyboard() }
        .task(id: panel.isOpen) { await fill() }
    }

    /// Always there, as high as nothing while it is closed: what comes new has no size to grow from.
    private var glass: some View {
        let height = room.height(free: free, pulled: pulled)
        return VStack(spacing: 0) {
            if panel.isOpen || isFilled {
                grabber
                inside($isSearching)
            }
        }
        // What is in it does not shrink with it, or it would be empty before it is gone.
        .frame(height: max(height, room.lowHeight), alignment: .top)
        .frame(height: height, alignment: .top)
        .frame(maxWidth: .infinity)
        .clipShape(shape)
        .glassEffect(.regular, in: shape)
        // Or a tap between two buttons would go to the messages behind it.
        .contentShape(shape)
        // Glass keeps drags from what is inside it.
        .overlay(alignment: .top) { edge }
        // Closed, it would still take touches meant for the lowest message.
        .allowsHitTesting(panel.isOpen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .accessibilityAction(.escape) { panel.close() }
        .accessibilityHidden(true, isEnabled: !panel.isOpen)
        .opacity(panel.isOpen || isFilled ? 1 : 0)
        .padding(.horizontal, 12)
        // The composer leaves the other half.
        .padding(.bottom, PanelRoom.gap / 2)
        // The field can take the focus from the search, and the keyboard stays where it is then.
        .animation(ComposerPanel.motion, value: isWriting.wrappedValue)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private var free: CGFloat { pageHeight - composerHeight }

    private static var edgeHeight: CGFloat { 20 }

    /// Shows where a finger can pull at the panel, which `edge` follows.
    private var grabber: some View {
        Capsule()
            .fill(Color.papoMuted.opacity(0.5))
            .frame(width: 36, height: 4)
            .frame(maxWidth: .infinity)
            .frame(height: Self.edgeHeight)
            .accessibilityHidden(true)
    }

    /// VoiceOver does without it: everything can be reached at either height, and its own gesture closes
    /// the panel.
    private var edge: some View {
        // Higher than the grabber looks, over the gap above the panel.
        Color.clear
            .frame(height: Self.edgeHeight + PanelRoom.gap)
            .contentShape(.rect)
            .gesture(
                // On the screen: the grabber itself moves along.
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .updating($pulled) { drag, pulled, _ in pulled = -drag.translation.height }
                    .onEnded { drag in
                        let next = room.panel(
                            free: free, pulled: -drag.translation.height,
                            upwardPerSecond: -drag.velocity.height)
                        panel.settle(next)
                    }
            )
            .accessibilityHidden(true)
            .offset(y: -PanelRoom.gap)
    }

    /// Notes how high the keyboard is once it rests. On its way out it can be a little lower while the
    /// field still counts as written in.
    private func noteKeyboard() async {
        guard PanelRoom.isKeyboard(keyboard) else { return }
        guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        if isWriting.wrappedValue { usualKeyboard = keyboard }
    }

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
