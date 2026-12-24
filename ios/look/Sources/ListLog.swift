//! What SwiftUI and UIKit each say of the list, for the one launch that sets LOOK_GEOMETRY. Read it
//! with `simctl spawn <device> log stream --predicate 'subsystem == "papo.look.scroll"'`.

import SwiftUI
import UIKit
import os

enum ListLog {
    nonisolated private static let trial =
        ProcessInfo.processInfo.environment["LOOK_SCROLL"] ?? "control"
    nonisolated private static let isOn =
        ProcessInfo.processInfo.environment["LOOK_GEOMETRY"] != nil
    nonisolated private static let log = Logger(subsystem: "papo.look.scroll", category: "geometry")

    /// A list that never comes to rest would fill the log.
    nonisolated(unsafe) private static var left = 1500

    nonisolated static func note(_ list: ScrollGeometry) {
        guard isOn, left > 0 else { return }
        left -= 1
        let line =
            "\(trial) SwiftUI offset \(list.contentOffset.y) content \(list.contentSize.height)"
            + " container \(list.containerSize.height)"
            + " insets \(list.contentInsets.top) \(list.contentInsets.bottom)"
            + " visible \(list.visibleRect.minY) \(list.visibleRect.maxY) past \(list.past)"
        log.log("\(line, privacy: .public)")
    }

    static func note(_ list: UIScrollView, past: CGFloat) {
        guard isOn, left > 0 else { return }
        left -= 1
        let line =
            "\(trial) UIKit offset \(list.contentOffset.y) content \(list.contentSize.height)"
            + " bounds \(list.bounds.height)"
            + " insets \(list.adjustedContentInset.top) \(list.adjustedContentInset.bottom)"
            + " past \(past)"
        log.log("\(line, privacy: .public)")
    }
}
