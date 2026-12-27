//! A page of the web over whatever Papo shows, in Apple's own page for it. Papo sees nothing of what
//! happens there.

import SafariServices

enum PageOverPapo {
    /// The page that waits for its turn.
    private static var opening: Task<Void, Never>?

    /// Not over the question about the link, which goes away then and would take the page with it.
    static func open(_ page: URL) {
        opening?.cancel()
        opening = Task {
            guard let top = await UIViewController.freeTop(where: { !($0 is LinkSheet) }),
                !(top is SFSafariViewController)
            else { return }
            top.present(SFSafariViewController(url: page), animated: true)
        }
    }
}
