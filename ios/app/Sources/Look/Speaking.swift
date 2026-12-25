//! What VoiceOver says by itself, about something that changed away from its focus.

import SwiftUI

/// Has VoiceOver say `words`, which are in the person's language already.
///
/// The focus often moves at the same moment, to a field or back from a menu. What it says there does
/// not cut this off.
func speak(_ words: String) {
    var words = AttributedString(words)
    words.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(words).post()
}
