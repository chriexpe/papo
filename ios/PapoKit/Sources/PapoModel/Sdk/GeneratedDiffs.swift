//! The generated diff of each list as the shared list edit. UniFFI has no generics, so the SDK
//! publishes one enum per kind of row; they all have the same cases.

import PapoFFI

extension FfiAccountDiff {
    var listEdit: SdkListEdit<FfiSavedAccount> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiChannelDiff {
    var listEdit: SdkListEdit<FfiChannelItem> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiDirectMessageDiff {
    var listEdit: SdkListEdit<FfiDirectMessageItem> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiListedMemberDiff {
    var listEdit: SdkListEdit<FfiListedMember> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiMemberDiff {
    var listEdit: SdkListEdit<FfiMemberItem> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiOutgoingDiff {
    var listEdit: SdkListEdit<FfiOperation> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiRemovalDiff {
    var listEdit: SdkListEdit<FfiRemovalJob> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiServerDiff {
    var listEdit: SdkListEdit<FfiSavedServer> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiTimelineDiff {
    var listEdit: SdkListEdit<FfiTimelineItem> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}

extension FfiRoleDiff {
    var listEdit: SdkListEdit<FfiRoleLabel> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}
