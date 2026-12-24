//! The bottom panels: the frame of People and Pins, the pinned messages, and Papo's confirmation.

import SwiftUI

/// Apple's half-height sheet with its close button. What it opens is pushed inside it, so there is
/// never a sheet on a sheet.
struct Panel<Content: View>: View {
    /// Given how the panel's lists draw their own background: it would hide the glass of the
    /// half-height sheet, but at full height the sheet is opaque and the rows need it again.
    @ViewBuilder let content: (Visibility) -> Content

    @Environment(\.dismiss) private var dismiss
    @State private var height = PresentationDetent.medium

    var body: some View {
        NavigationStack {
            content(height == .medium ? .hidden : .automatic)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }.tint(.primary)
                    }
                }
        }
        .presentationDetents([.medium, .large], selection: $height)
        .presentationDragIndicator(.visible)
    }
}

struct PinsSheet: View {
    var body: some View {
        Panel { background in
            List {
                MessageCard(message: Message.tonight[0])
                    .listRowInsets(EdgeInsets())
            }
            .scrollContentBackground(background)
            .navigationTitle("Pinned messages")
        }
    }
}

/// What is about to be deleted, over two equal buttons. Apple's own dialog shows only text.
struct DeleteSheet: View {
    let message: Message

    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 300

    var body: some View {
        VStack(spacing: 16) {
            Text("Delete this message?").font(.headline)
            MessageCard(message: message)
                .background(Color.papoContent, in: .rect(cornerRadius: 18, style: .continuous))
            Text("This removes the message for everyone. You can’t undo it.")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                button("Cancel", .primary).tint(.papoTile)
                button("Delete", .white).tint(.papoLeave)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(.horizontal, 16)
        .padding(.top, 28)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            self.height = height
        }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }

    private func button(_ name: LocalizedStringKey, _ colour: Color) -> some View {
        Button {
            dismiss()
        } label: {
            Text(name)
                .fontWeight(.semibold)
                .foregroundStyle(colour)
                .frame(maxWidth: .infinity)
        }
    }
}

/// A message to look at, not to act on.
private struct MessageCard: View {
    let message: Message

    var body: some View {
        MessageRow(message: message, isCopy: true, openProfile: {}, delete: {})
            .padding(.bottom, 14)
            .allowsHitTesting(false)
    }
}
