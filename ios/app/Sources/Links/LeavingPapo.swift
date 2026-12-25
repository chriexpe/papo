//! The one way from Papo to a page on the web or into a mail, for links in messages, cards, menus and
//! the pages of providers. Whether a link asks first is `LinkTrust`'s to say, and the question
//! `LinkSheet`'s.

import PapoFFI
import PapoModel
import SwiftUI

extension AppModel {
    /// `account` is the one that shows the link: those to its own server need no question. Nil for a
    /// link that comes from no server.
    func openLink(_ link: URL, of account: FfiAccountId?) {
        switch links.answer(to: link, fromServer: account.flatMap(face(of:))?.server.address) {
        case .open(let address):
            leave(for: address)
        case .ask(let page):
            LinkSheet.ask(about: page) { [self] isTrusted in
                if isTrusted { links.trust(page.host) }
                leave(for: page.url)
            }
        case .refuse:
            tellUnopened()
        }
    }

    private func leave(for address: URL) {
        UIApplication.shared.open(address) { [self] isOpened in
            if !isOpened { tellUnopened() }
        }
    }

    /// Where the link was may have closed by then, as a menu does.
    private func tellUnopened() {
        outcomes.report(String(localized: "Couldn’t open this link."))
    }
}
