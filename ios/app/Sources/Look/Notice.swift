//! What a screen says when it has nothing to show, with what can be done about it.

import SwiftUI

struct Notice<Actions: View>: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    var icon: String?
    @ViewBuilder let actions: Actions

    init(
        _ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, icon: String? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 8) {
            if let icon {
                Image(decorative: icon).foregroundStyle(Color.papoMuted).padding(.bottom, 4)
            }
            Text(title).font(.headline)
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(Color.papoMuted)
            }
            actions.padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
