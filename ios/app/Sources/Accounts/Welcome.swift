//! What greets a person who has no server yet, above the address of their first one.

import SwiftUI

struct Welcome: View {
    @ScaledMetric private var iconSize: CGFloat = 28

    var body: some View {
        VStack(spacing: 8) {
            Image(decorative: "chat")
                .resizable()
                .frame(width: iconSize, height: iconSize)
                .foregroundStyle(Color.papoOnTint)
                .padding(14)
                .background(.tint, in: .rect(cornerRadius: 18, style: .continuous))
                .padding(.bottom, 8)
            Text("Good conversations\nstart here.")
                .font(.title.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("welcome")
            Text("Your server. Your community.")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
        }
        .multilineTextAlignment(.center)
        .padding(.bottom, 12)
    }
}
