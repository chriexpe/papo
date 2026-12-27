//! What the filters of the audit log call their choices.

import PapoFFI
import SwiftUI

extension FfiAuditFamily {
    var name: String {
        switch self {
        case .messages: String(localized: "Messages")
        case .channels: String(localized: "Channels")
        case .roles: String(localized: "Roles")
        case .members: String(localized: "Members")
        case .server: String(localized: "Server")
        }
    }
}

extension FfiAuditPeriod {
    var name: String {
        switch self {
        case .any: String(localized: "Any date")
        case .today: String(localized: "Today")
        case .week: String(localized: "Last 7 days")
        case .month: String(localized: "Last 30 days")
        }
    }
}
