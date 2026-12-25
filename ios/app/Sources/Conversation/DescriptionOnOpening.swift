//! What a channel is about, unfolded under its title for a moment when the channel opens. It folds by
//! itself, unless the person folded it before that: what they unfold afterwards is theirs.

import SwiftUI

extension View {
    /// `isShown` is what the title unfolds. `isWanted` counts when the channel opens.
    func descriptionOnOpening(
        of subject: ConversationSubject?, isWanted: Bool, isShown: Binding<Bool>
    ) -> some View {
        modifier(
            DescriptionOnOpening(subject: subject, isWanted: isWanted, isShown: isShown))
    }
}

private struct DescriptionOnOpening: ViewModifier {
    let subject: ConversationSubject?
    let isWanted: Bool
    @Binding var isShown: Bool

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken
    /// The channel was known once, which is when it opened.
    @State private var hasOpened = false
    /// Whether what is unfolded now came by itself.
    @State private var isOwn = false

    private static let time = Duration.seconds(6)

    func body(content: Content) -> some View {
        content
            .task(id: subject == nil) { await open() }
            .onChange(of: isShown) { if !isShown { isOwn = false } }
    }

    private func open() async {
        guard let subject, !hasOpened else { return }
        hasOpened = true
        guard isWanted, subject.hasDescription, !isShown else { return }
        isOwn = true
        unfold(true)
        // Nobody knows how long reading it out takes, nor whether that has begun.
        guard !isSpoken else { return }
        try? await Task.sleep(for: Self.time)
        // Also when the page is left before that.
        if isOwn { unfold(false) }
    }

    private func unfold(_ isUnfolded: Bool) {
        withAnimation(reducesMotion ? .smooth : .bouncy(duration: 0.45)) { isShown = isUnfolded }
    }
}

extension ConversationSubject {
    /// Whether a channel says what it is about.
    fileprivate var hasDescription: Bool {
        if case .channel(let channel) = self { channel.topic?.isEmpty == false } else { false }
    }
}
