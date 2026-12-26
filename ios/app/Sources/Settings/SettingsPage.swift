//! The frame of a page of settings: Apple's grouped list under Papo's pill, and the light on the row
//! that the search led to.

import SwiftUI

struct SettingsPage<Content: View>: View {
    let name: String
    /// Sections whose rows are all a `settingsRow`.
    @ViewBuilder let content: Content

    @Environment(\.soughtSetting) private var sought
    @State private var lit: Setting?
    /// Not once more when the person comes back from a page further inside.
    @State private var wasLit = false

    var body: some View {
        ScrollViewReader { list in
            List { content }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .pageBar(name)
                .environment(\.litSetting, lit)
                .task { await lightSought(in: list) }
        }
    }

    private func lightSought(in list: ScrollViewProxy) async {
        guard let sought, !wasLit else { return }
        wasLit = true
        list.scrollTo(sought, anchor: .center)
        lit = sought
        try? await Task.sleep(for: .seconds(2.2))
        withAnimation(.smooth) { lit = nil }
    }
}

/// What the top pill says on a page: its name after the way back.
struct PageTitle: View {
    let name: String
    /// Brings back the call's row where it is folded in here.
    let unfoldCall: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 0) {
            IconButton("chevron-left", "Back") { dismiss() }
                .accessibilityIdentifier("back")
            Text(verbatim: name)
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings-title")
            if let unfoldCall {
                CallCapsule(unfold: unfoldCall).transition(.blurReplace)
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, unfoldCall == nil ? 14 : 7)
    }
}

extension View {
    /// How a row of a `SettingsPage` looks. `setting` is what the search finds it by.
    @ViewBuilder func settingsRow(_ setting: Setting? = nil) -> some View {
        if let setting {
            id(setting).listRowBackground(SettingsGround(setting: setting))
        } else {
            listRowBackground(Color.papoRow)
        }
    }

    /// A row that brings its own ground, or needs none.
    func bareRow() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }
}

private struct SettingsGround: View {
    let setting: Setting

    @Environment(\.litSetting) private var lit

    var body: some View { lit == setting ? Color.papoSelected : Color.papoRow }
}

private nonisolated struct SoughtSettingKey: EnvironmentKey {
    static let defaultValue: Setting? = nil
}

private nonisolated struct LitSettingKey: EnvironmentKey {
    static let defaultValue: Setting? = nil
}

extension EnvironmentValues {
    /// The row that the search leads to, for the page that it is on.
    nonisolated var soughtSetting: Setting? {
        get { self[SoughtSettingKey.self] }
        set { self[SoughtSettingKey.self] = newValue }
    }

    /// The row that is lit now.
    fileprivate nonisolated var litSetting: Setting? {
        get { self[LitSettingKey.self] }
        set { self[LitSettingKey.self] = newValue }
    }
}
