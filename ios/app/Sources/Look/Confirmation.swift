//! Papo's question before something is lost: a small sheet with two equal buttons, Cancel on the
//! left and the red action on the right. Closing it any other way cancels.

import SwiftUI

struct Confirmation<Subject: View>: View {
    /// Both already in the person's language: they may name a server or a person, whose text must
    /// not be read as Markdown.
    let question: String
    let detail: String?
    let action: LocalizedStringKey
    /// Nil where SwiftUI presents it, which does this by itself.
    var sheet: UIKitSheet?
    let confirm: () -> Void
    /// Shows what will be lost, where words alone do not say which one it is.
    @ViewBuilder let subject: Subject

    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 200

    var body: some View {
        // Scrolls only when large text needs more room than the screen has.
        ScrollView {
            VStack(spacing: 16) {
                Text(verbatim: question).font(.headline).accessibilityAddTraits(.isHeader)
                subject
                if let detail {
                    Text(verbatim: detail).font(.subheadline).foregroundStyle(Color.papoMuted)
                }
                HStack(spacing: 8) {
                    button(name: "Cancel", colour: .primary) {}
                        .tint(.papoTile)
                        .accessibilityIdentifier("confirmation-cancel")
                    button(name: action, colour: .white, then: confirm)
                        .tint(.papoDanger)
                        .accessibilityIdentifier("confirmation-action")
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.top, 28)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                self.height = height
                sheet?.measured(height)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }

    private func button(
        name: LocalizedStringKey, colour: Color, then action: @escaping () -> Void
    ) -> some View {
        Button {
            if let sheet { sheet.close() } else { dismiss() }
            action()
        } label: {
            Text(name)
                .fontWeight(.semibold)
                .foregroundStyle(colour)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// What a confirmation needs of a sheet that UIKit presents: to be as high as it is, and to close.
struct UIKitSheet {
    let measured: (_ height: CGFloat) -> Void
    let close: () -> Void
}

extension Confirmation where Subject == EmptyView {
    init(
        question: String, detail: String, action: LocalizedStringKey,
        confirm: @escaping () -> Void
    ) {
        self.init(question: question, detail: detail, action: action, confirm: confirm) {}
    }
}
