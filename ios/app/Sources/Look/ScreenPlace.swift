//! Where something in a row is on the screen at this moment. SwiftUI hears nothing when UIKit scrolls
//! the row, so this asks a view of UIKit's that lies behind it.

import SwiftUI

struct ScreenPlace: UIViewRepresentable {
    final class Mark {
        fileprivate weak var view: UIView?

        /// Nil once the row has gone from the screen.
        var frame: CGRect? {
            guard let view, view.window != nil else { return nil }
            return view.convert(view.bounds, to: nil)
        }
    }

    let mark: Mark

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { mark.view = view }
}
