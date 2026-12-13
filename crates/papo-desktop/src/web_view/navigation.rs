//! What a provider page may load (`docs/design.md` §15.3), as WKWebView asks it: the main frame
//! stays on its player (`ProviderPlayer::keeps`); a page elsewhere, or a new window, that the
//! person asked for (a press in the page just before) goes to the browser through §9's link
//! rules; anything else is refused, and a refusal before the player's document arrived fails
//! the player. Frames inside the
//! player load over HTTPS (and the empty documents players make); downloads, attachments and
//! error responses never show. The same rules as WPE's (`policy`), for WebKit's questions.
//!
//! Pure: owns the decisions; the macOS adapter (`webkit`) asks them and carries them out.

/// Where a navigation would load.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Target {
    /// The page's own document.
    MainFrame,
    /// A frame inside it.
    Subframe,
    /// A new window.
    NewWindow,
}

/// What a navigation asks.
#[derive(Clone, Copy, Debug)]
pub(super) struct Navigation<'a> {
    pub(super) target: Target,
    pub(super) address: &'a str,
    /// The person pressed or typed in the page within the last second (`webkit`'s gesture gate,
    /// as WPE's user-gesture flag): what they asked for, not what the page did on its own.
    pub(super) gesture: bool,
    /// WebKit would download it rather than show it.
    pub(super) download: bool,
    /// The player's document already arrived.
    pub(super) painted: bool,
}

/// The answer to a navigation.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(super) enum Decision {
    Allow,
    Refuse,
    /// Refused, and opened in the browser.
    Browser(String),
    /// Refused, and the player failed: its document can't load.
    Fail,
}

/// The answer to `navigation`; `keeps` says whether an address is still the player.
pub(super) fn decide(navigation: &Navigation<'_>, keeps: impl Fn(&str) -> bool) -> Decision {
    let scheme = scheme(navigation.address);
    let https = scheme == "https";
    let web = https || scheme == "http";
    let asked = navigation.gesture;
    let fail_if_unpainted = || {
        if navigation.painted {
            Decision::Refuse
        } else {
            Decision::Fail
        }
    };
    match navigation.target {
        Target::NewWindow if asked && https => Decision::Browser(navigation.address.to_owned()),
        Target::MainFrame if navigation.download => fail_if_unpainted(),
        Target::MainFrame if keeps(navigation.address) => Decision::Allow,
        Target::MainFrame if asked && web => Decision::Browser(navigation.address.to_owned()),
        Target::MainFrame => fail_if_unpainted(),
        Target::Subframe
            if !navigation.download
                && (https || matches!(navigation.address, "about:blank" | "about:srcdoc")) =>
        {
            Decision::Allow
        }
        Target::NewWindow | Target::Subframe => Decision::Refuse,
    }
}

/// What a response carries, as WebKit's navigation response says.
#[derive(Clone, Copy, Debug)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "the facts WebKit gives about one response, each a yes or a no"
)]
pub(super) struct Response<'a> {
    pub(super) main_frame: bool,
    pub(super) address: &'a str,
    /// WebKit can show its type.
    pub(super) can_show: bool,
    /// `Content-Disposition: attachment`.
    pub(super) attachment: bool,
    /// Its HTTP status, when it has one.
    pub(super) status: Option<u16>,
    pub(super) painted: bool,
}

/// Whether `response` may show; a refused main document before the player arrived fails it.
pub(super) fn decide_response(response: &Response<'_>, keeps: impl Fn(&str) -> bool) -> Decision {
    let kept = !response.main_frame || keeps(response.address);
    let shows = response.can_show
        && !response.attachment
        && response.status.is_none_or(|status| status < 400);
    if kept && shows {
        Decision::Allow
    } else if response.main_frame && !response.painted {
        Decision::Fail
    } else {
        Decision::Refuse
    }
}

/// `address`'s scheme, lower case; empty without one.
fn scheme(address: &str) -> String {
    address
        .split_once(':')
        .map(|(scheme, _)| scheme.to_ascii_lowercase())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    const PLAYER: &str = "https://www.youtube-nocookie.com/embed/abc";

    fn keeps(address: &str) -> bool {
        address == PLAYER
    }

    fn navigation(target: Target, address: &str) -> Navigation<'_> {
        Navigation {
            target,
            address,
            gesture: false,
            download: false,
            painted: false,
        }
    }

    #[test]
    fn the_main_frame_stays_on_its_player() {
        let player = navigation(Target::MainFrame, PLAYER);
        assert_eq!(decide(&player, keeps), Decision::Allow);
        let elsewhere = navigation(Target::MainFrame, "https://example.com/");
        assert_eq!(
            decide(&elsewhere, keeps),
            Decision::Fail,
            "before it arrived"
        );
        let later = Navigation {
            painted: true,
            ..elsewhere
        };
        assert_eq!(
            decide(&later, keeps),
            Decision::Refuse,
            "after: the player stays"
        );
    }

    #[test]
    fn a_link_elsewhere_goes_to_the_browser_only_when_the_person_asked() {
        let clicked = Navigation {
            gesture: true,
            painted: true,
            ..navigation(Target::MainFrame, "https://www.youtube.com/watch?v=abc")
        };
        assert_eq!(
            decide(&clicked, keeps),
            Decision::Browser("https://www.youtube.com/watch?v=abc".into())
        );
        let scripted = Navigation {
            gesture: false,
            ..clicked
        };
        assert_eq!(decide(&scripted, keeps), Decision::Refuse);
        let other_scheme = Navigation {
            address: "itms-apps://app",
            ..clicked
        };
        assert_eq!(decide(&other_scheme, keeps), Decision::Refuse);
    }

    #[test]
    fn a_new_window_opens_only_in_the_browser_and_only_over_https() {
        let asked = Navigation {
            gesture: true,
            ..navigation(Target::NewWindow, "https://example.com/")
        };
        assert_eq!(
            decide(&asked, keeps),
            Decision::Browser("https://example.com/".into())
        );
        let plain = Navigation {
            address: "http://example.com/",
            ..asked
        };
        assert_eq!(decide(&plain, keeps), Decision::Refuse);
        let popup = navigation(Target::NewWindow, "https://example.com/");
        assert_eq!(decide(&popup, keeps), Decision::Refuse);
    }

    #[test]
    fn frames_load_over_https_or_empty_and_downloads_never() {
        let frame = navigation(Target::Subframe, "https://cdn.example/frame");
        assert_eq!(decide(&frame, keeps), Decision::Allow);
        let blank = navigation(Target::Subframe, "about:blank");
        assert_eq!(decide(&blank, keeps), Decision::Allow);
        let plain = navigation(Target::Subframe, "http://cdn.example/frame");
        assert_eq!(decide(&plain, keeps), Decision::Refuse);
        let download = Navigation {
            download: true,
            ..frame
        };
        assert_eq!(decide(&download, keeps), Decision::Refuse);
        let main_download = Navigation {
            download: true,
            ..navigation(Target::MainFrame, PLAYER)
        };
        assert_eq!(decide(&main_download, keeps), Decision::Fail);
    }

    #[test]
    fn a_response_shows_only_the_player_s_viewable_document() {
        let response = Response {
            main_frame: true,
            address: PLAYER,
            can_show: true,
            attachment: false,
            status: Some(200),
            painted: false,
        };
        assert_eq!(decide_response(&response, keeps), Decision::Allow);
        let error = Response {
            status: Some(404),
            ..response
        };
        assert_eq!(decide_response(&error, keeps), Decision::Fail);
        let attachment = Response {
            attachment: true,
            painted: true,
            ..response
        };
        assert_eq!(decide_response(&attachment, keeps), Decision::Refuse);
        let frame = Response {
            main_frame: false,
            address: "https://cdn.example/x",
            ..response
        };
        assert_eq!(decide_response(&frame, keeps), Decision::Allow);
    }
}
