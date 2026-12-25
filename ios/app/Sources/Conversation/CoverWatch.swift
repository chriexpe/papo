//! Whether something was presented over the app's pages, such as a sheet or a file. UIKit tells nobody,
//! so this looks when it is told to, and by itself only until that is gone again.

import UIKit

final class CoverWatch {
    private weak var page: UIViewController?
    /// Where the page is, or was. What fills the whole screen takes the page out of it.
    private weak var window: UIWindow?
    /// Called with the first look and whenever it changes.
    private let changed: (_ isObscured: Bool) -> Void
    private var wasObscured: Bool?

    init(of page: UIViewController, changed: @escaping (_ isObscured: Bool) -> Void) {
        self.page = page
        self.changed = changed
    }

    private var isObscured: Bool {
        window?.rootViewController?.presentedViewController != nil
    }

    func look() {
        if let window = page?.viewIfLoaded?.window { self.window = window }
        let isObscured = isObscured
        guard isObscured != wasObscured else { return }
        wasObscured = isObscured
        changed(isObscured)
        guard isObscured else { return }
        Task { [weak self] in
            while self?.isObscured == true {
                try? await Task.sleep(for: .milliseconds(250))
            }
            self?.look()
        }
    }
}
