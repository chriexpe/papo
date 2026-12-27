//! The one way from Papo to a page on the web or into a mail, for links in messages, cards, menus and
//! the pages of providers. Whether a link asks first and where it opens is `LinkTrust`'s to say, the
//! question is `LinkSheet`'s, and the page over Papo `PageOverPapo`'s.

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
        // Apple's page takes nothing else, such as a mail.
        let isPage = ["http", "https"].contains(address.scheme?.lowercased())
        if links.opensInside, isPage { return PageOverPapo.open(address) }
        UIApplication.shared.open(address) { [self] isOpened in
            if !isOpened { tellUnopened() }
        }
    }

    /// Where the link was may have closed by then, as a menu does.
    private func tellUnopened() {
        outcomes.report(String(localized: "Couldn’t open this link."))
    }
}
