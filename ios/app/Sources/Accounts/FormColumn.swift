//! What the account forms are built from: the column that scrolls with the keyboard, its main button
//! and the links under it, and what stands there while the server is being reached.

import SwiftUI

/// In the middle of the room there is, as long as it fits. A panel gives it just the room it needs.
/// Draws no background: the place or the panel around it has one.
struct FormColumn<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(PanelPage.self) private var panel: PanelPage?

    var body: some View {
        GeometryReader { room in
            ScrollView {
                VStack(spacing: 20) { content }
                    .padding([.horizontal, .bottom], 24)
                    .padding(.top, panel == nil ? 24 : 8)
                    .frame(maxWidth: .infinity, minHeight: panel == nil ? room.size.height : nil)
            }
            .setsPanelHeight()
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

/// The one thing a step is for. It can always be pressed: a form that is not complete answers by
/// going to the field that needs something.
struct MainButton: View {
    /// While it works, what it is doing.
    let name: LocalizedStringKey
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy { ProgressView().tint(Color.papoOnTint) }
                Text(name).fontWeight(.semibold)
            }
            .foregroundStyle(Color.papoOnTint)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .allowsHitTesting(!isBusy)
    }
}

/// Text to tap, with a full-size touch target.
struct LinkButton: View {
    let name: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.subheadline)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
    }
}

/// In place of the fields, when there is nothing to fill in.
struct ConnectingLine: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Connecting to your server…").font(.subheadline).foregroundStyle(Color.papoMuted)
        }
        .padding(.vertical, 24)
        .accessibilityElement(children: .combine)
    }
}
