//! What a role may do in a channel that lists it, one right at a time.

public import PapoFFI

public enum ChannelRight: CaseIterable, Hashable, Sendable {
    case read, send, delete, voice

    /// Those that mean something in a channel of this kind.
    public static func all(in kind: FfiChannelKind) -> [ChannelRight] {
        switch kind {
        case .voice: allCases
        case .text: [.read, .send, .delete]
        case .category: []
        }
    }
}

extension FfiChannelRoleAccess {
    public subscript(right: ChannelRight) -> Bool {
        get {
            switch right {
            case .read: read
            case .send: send
            case .delete: delete
            case .voice: voice
            }
        }
        set {
            switch right {
            case .read: read = newValue
            case .send: send = newValue
            case .delete: delete = newValue
            case .voice: voice = newValue
            }
        }
    }

    /// What a role gets that is added to a channel.
    init(newRole roleId: String) {
        let rights = newChannelRoleAccess()
        self.init(
            roleId: roleId, read: rights.read, send: rights.send, delete: rights.delete,
            voice: rights.voice)
    }

    /// The backend takes all of a role's rights at once.
    var request: FfiUpdateChannelPermissionsRequest {
        FfiUpdateChannelPermissionsRequest(
            permissions: FfiChannelPermissions(
                readChannel: read, sendMessages: send, deleteMessages: delete, connectVoice: voice))
    }
}
