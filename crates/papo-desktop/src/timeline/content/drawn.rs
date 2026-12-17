//! Which content a message's row draws: none for a GIF-only message (§16), else its parsed
//! content with each link that has a card drawn as Links that have a card says
//! (`papo-link-cards-design.md` §2.1). The view and a selection's copy read the same, so a copy
//! finds the texts the view drew; the menu's Copy text, Copy as Markdown and Edit read the
//! message itself.

use std::borrow::Cow;

use papo_sdk::Message;
use papo_sdk_ui::CardLinkSetting;
use papo_sdk_ui::message_content::MessageContent;

/// What the row of `message`, parsed as `content`, draws. `card_links` is `None` when Show link
/// previews is off: no card, no change.
pub(crate) fn drawn_content<'a>(
    message: &Message,
    content: &'a MessageContent,
    card_links: Option<CardLinkSetting>,
) -> Cow<'a, MessageContent> {
    if papo_sdk_ui::hides_text(message) {
        return Cow::Owned(MessageContent::default());
    }
    let Some(setting) = card_links else {
        return Cow::Borrowed(content);
    };
    let previews = papo_sdk_ui::link_previews(message);
    match papo_sdk_ui::card_link_content(content, &previews, setting) {
        Some(drawn) => Cow::Owned(drawn),
        None => Cow::Borrowed(content),
    }
}
