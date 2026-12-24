//! The generated timeline diff as the shared list edit.

import PapoFFI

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
