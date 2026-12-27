//! One thing that somebody changes about the roles of a server or about who has them.

import Foundation
public import PapoFFI

public enum RoleChange: Sendable {
    /// Without a colour and without permissions.
    case create(name: String)
    case name(role: String, String)
    /// Nil for none.
    case colour(role: String, FfiRgb?)
    case permission(role: String, FfiRolePermission, isGiven: Bool)
    /// Takes it from everybody too.
    case delete(role: String)
    case give(role: String, to: String)
    case take(role: String, from: String)

    /// What it changes. Two changes of one part would race each other.
    public enum Part: Hashable, Sendable {
        case newRole
        case name(role: String)
        case colour(role: String)
        case permission(role: String, FfiRolePermission)
        case existence(role: String)
        case holder(role: String, person: String)
    }

    public var part: Part {
        switch self {
        case .create: .newRole
        case .name(let role, _): .name(role: role)
        case .colour(let role, _): .colour(role: role)
        case .permission(let role, let permission, _): .permission(role: role, permission)
        case .delete(let role): .existence(role: role)
        case .give(let role, let person), .take(let role, let person):
            .holder(role: role, person: person)
        }
    }

    /// The role as it is once the server took the change. As it was for what no role says of itself.
    func applied(to role: FfiServerRole) -> FfiServerRole {
        var changed = role
        switch self {
        case .name(role.label.id, let name):
            changed.label.name = name
        case .colour(role.label.id, let colour):
            changed.label.color = colour?.hex
            changed.label.rgb = colour
        case .permission(role.label.id, let permission, let isGiven):
            changed.grants = role.grants.map { grants in
                // In the SDK's order, so that the same grants are equal.
                rolePermissions().filter { $0 == permission ? isGiven : grants.contains($0) }
            }
        default: break
        }
        return changed
    }
}

extension FfiRgb {
    /// As servers write a colour.
    public var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    /// Nil for what no server writes.
    init?(hex: String) {
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit),
            let parts = UInt32(hex.dropFirst(), radix: 16)
        else { return nil }
        self.init(
            red: UInt8(parts >> 16), green: UInt8(parts >> 8 & 0xFF), blue: UInt8(parts & 0xFF))
    }
}
