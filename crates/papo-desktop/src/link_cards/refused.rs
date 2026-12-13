//! A card's relayed clip that can never play (`docs/design.md` §15.3's Refused): the site
//! refuses it for good, the server no longer has it, or it is past what a stream may read. The
//! card's box shows "{provider} doesn't allow this video to play here." and Open in browser
//! only, since Retry cannot help. Owns this look; telling the failure is `video_store`'s, the
//! panel's style `player`'s.

use rune::{El, row};

use super::player::{failure_panel, panel_button};
use super::view::card_key;
use super::{CardPress, provider_of};
use crate::design::{Look, PLAYER_BUTTON_GAP_PT};
use crate::icons::EXTERNAL;
use crate::message_media::received::{MediaAt, MediaStyle};
use crate::strings;
use crate::timeline::TimelineHost;
use papo_sdk_ui::LinkPreview;

/// `preview`'s refused clip over `base`, its reserved box.
pub(super) fn refused_clip<S: TimelineHost>(
    base: El,
    at: MediaAt,
    preview: &LinkPreview,
    style: &MediaStyle,
    look: &Look,
) -> El {
    let site = provider_of(preview);
    let message = if site.is_empty() {
        strings::embed_refused_unnamed().to_owned()
    } else {
        strings::embed_refused(&site)
    };
    let mut buttons = row().gap(PLAYER_BUTTON_GAP_PT);
    if style.interactive && preview.page().is_some() {
        buttons = buttons.child(
            panel_button(
                format!("{}-refused-browser", card_key(at)),
                strings::embed_open_browser(),
                Some(&EXTERNAL),
                look,
            )
            .on_press(move |host: &mut S, tx: &mut rune::Tx| {
                host.card_pressed(at, CardPress::OpenInBrowser, tx);
            }),
        );
    }
    base.child(failure_panel(&message, buttons, look))
}
