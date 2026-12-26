//! Apple's sheet with its close button, for what belongs to the screen under it. It is as high as its
//! page, and iOS lifts it over the keyboard.

import SwiftUI

struct Panel<Content: View>: View {
    let title: Text
    /// The heights it can have while its page does not say how high it is, or is too high to show
    /// whole. It opens at the lowest of them.
    let detents: Set<PresentationDetent>
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss
    @State private var page = PanelPage()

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
        .environment(page)
        .presentationDetents(page.shownWhole.map { [.height($0)] } ?? detents)
        .presentationDragIndicator(.visible)
    }
}

/// The page that a panel shows at this moment. In the environment only inside a panel.
@Observable
final class PanelPage {
    fileprivate var height: CGFloat?

    /// Nil when it takes more than three quarters of the screen: a panel with a long list opens low and
    /// is pulled up.
    fileprivate var shownWhole: CGFloat? {
        height.flatMap { $0 <= UIViewController.pagesHeight * 0.75 ? $0 : nil }
    }
}

extension ScrollView {
    /// Makes the panel around it as high as what it scrolls. Every page of a panel says this that can be
    /// reached from one that does, or the panel keeps the height of the page before. Goes directly on the
    /// scroll view: SwiftUI measures the first one it finds.
    func setsPanelHeight() -> some View { modifier(PanelHeight()) }
}

private struct PanelHeight: ViewModifier {
    @Environment(PanelPage.self) private var page: PanelPage?
    @State private var height: CGFloat?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                // The bars above it count. The room under it is the keyboard's or iOS's own.
                (geometry.contentSize.height + geometry.contentInsets.top).rounded(.up)
            } action: { _, height in
                self.height = height
                page?.height = height
            }
            // The page before shows again.
            .onAppear {
                if let height { page?.height = height }
            }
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
