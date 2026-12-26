//! The top pill of a page that is pushed over a place, such as those of the settings: the way back and
//! its name. A call is folded into it, and a tap brings back its row for as long as the page is open.

import PapoModel
import SwiftUI

extension View {
    /// `name` is in the person's language already.
    func pageBar(_ name: String) -> some View { modifier(PageBar(name: name)) }
}

private struct PageBar: ViewModifier {
    let name: String

    @Environment(AppModel.self) private var model
    @State private var isCallReopened = false

    func body(content: Content) -> some View {
        content.placeBar(showsCall: unfoldCall == nil) {
            PageTitle(name: name, unfoldCall: unfoldCall)
        }
    }

    /// Nil while the call has its row.
    private var unfoldCall: (() -> Void)? {
        guard model.call.place != nil, !isCallReopened else { return nil }
        return { withAnimation(.callMotion) { isCallReopened = true } }
    }
}
