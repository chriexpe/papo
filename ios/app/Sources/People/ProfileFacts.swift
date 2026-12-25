//! The rest of a profile, each part only for someone who has it: their roles, what they wrote about
//! themselves and since when they are on the server.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfileFacts: View {
    let roles: [FfiRoleLabel]
    /// Nil until the profile was read.
    let facts: FfiProfileItem?

    var body: some View {
        if !roles.isEmpty {
            SectionName(String(localized: "Roles"))
            ForEach(roles, id: \.id) { role in
                RoleRow(name: role.name ?? "", colour: role.rgb)
                    .blockRow(
                        isFirst: role.id == roles.first?.id, isLast: role.id == roles.last?.id)
            }
        }
        if let about = facts?.about {
            SectionName(String(localized: "About"))
            Text(verbatim: about)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .blockRow()
                .accessibilityIdentifier("about")
        }
        if let joined = facts?.joined {
            Text("Member since \(joined.formatted(date: .long, time: .omitted))")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .padding(.horizontal, 12)
                .padding(.top, 20)
        }
    }
}

private struct RoleRow: View {
    let name: String
    let colour: FfiRgb?

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(colour.map(Color.init(chosenMark:)) ?? .papoMuted)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(verbatim: name)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
