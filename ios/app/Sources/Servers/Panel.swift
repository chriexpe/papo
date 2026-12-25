//! Apple's sheet with its close button, half as high as the screen unless it needs more, for what
//! belongs to the screen under it.

import SwiftUI

struct Panel<Content: View>: View {
    let title: Text
    /// The heights it can have. It opens at the lowest of them.
    let detents: Set<PresentationDetent>
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss

    init(
        title: LocalizedStringKey, detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: () -> Content
    ) {
        self.init(title: Text(title), detents: detents, content: content)
    }

    init(
        title: Text, detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.detents = detents
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        PanelCloseButton { dismiss() }
                    }
                }
        }
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
    }
}

/// Also for a page further inside a panel, which has the way back where the first page has this.
struct PanelCloseButton: View {
    let close: () -> Void

    var body: some View {
        Button(role: .close, action: close)
            .tint(.primary)
            .accessibilityIdentifier("panel-close")
    }
}
