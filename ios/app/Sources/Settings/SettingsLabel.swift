//! What a row of the settings says: its name over a line, and before both an icon where the row leads
//! to a page.

import SwiftUI

struct SettingsLabel: View {
    let name: String
    let line: String?
    var icon: String?

    init(_ name: String, line: String? = nil, icon: String? = nil) {
        self.name = name
        self.line = line
        self.icon = icon
    }

    init(_ setting: Setting) { self.init(setting.name, line: setting.line) }

    var body: some View {
        HStack(spacing: 14) {
            if let icon { Image(decorative: icon).foregroundStyle(Color.papoMuted) }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name)
                if let line {
                    Text(verbatim: line).font(.subheadline).foregroundStyle(Color.papoMuted)
                }
            }
            // A menu would centre it.
            .multilineTextAlignment(.leading)
        }
    }
}
