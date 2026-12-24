//! How the words of a message look: bold, italic and struck through as written, code, links and the
//! people it mentions. A hidden spoiler is a block as large as its words, which are not drawn.

import PapoModel
import SwiftUI

extension AttributedString {
    /// `hidden` are the spoilers that nobody revealed yet.
    init(_ runs: [MessageText.Run], names: MentionNames, hiding hidden: Set<Int>) {
        self.init()
        for run in runs {
            append(
                AttributedString(
                    run, names: names, isHidden: run.spoiler.map(hidden.contains) ?? false))
        }
    }

    private init(_ run: MessageText.Run, names: MentionNames, isHidden: Bool) {
        self.init(run.words(names))
        self.inlinePresentationIntent = run.intent
        if isHidden {
            self.foregroundColor = Color.clear
            self.backgroundColor = Color.papoMuted
            return
        }
        self.link = run.link
        switch run.content {
        case .code:
            self.backgroundColor = Color.papoTile
        case .person:
            self.foregroundColor = Color.papoLink
        case .everyone:
            self.foregroundColor = Color.papoLink
            self.backgroundColor = Color.papoLink.opacity(0.12)
        case .text, .emoji:
            break
        }
    }
}

extension MessageText.Run {
    fileprivate var intent: InlinePresentationIntent {
        var intent: InlinePresentationIntent = []
        if isBold { intent.insert(.stronglyEmphasized) }
        if isItalic { intent.insert(.emphasized) }
        if isStruckThrough { intent.insert(.strikethrough) }
        switch content {
        case .code: intent.insert(.code)
        case .person, .everyone: intent.insert(.stronglyEmphasized)
        case .text, .emoji: break
        }
        return intent
    }
}
