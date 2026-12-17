//! Link cards' kinds and Quick Preview (`papo-link-cards-design.md` §7, drafts; Copy text and
//! its confirmation are Christian's addition of 2026-12-16). The catalog entries are `card.*`
//! and `preview.*`.

use papo_sdk_ui::CardState;

use super::{I18N, Key, PluralKey, catalog};

/// "Read more", under a card's cut text.
pub(crate) fn card_read_more() -> &'static str {
    text!("card.read_more")
}

/// Read more, spoken when the card names its author: "Read the whole post by {author}".
pub(crate) fn card_read_more_label(author: &str) -> String {
    template!("card.read_more.label", "author" => author)
}

/// "Preview": the link menu's and the message menu's item that opens Quick Preview.
pub(crate) fn card_preview() -> &'static str {
    text!("card.preview")
}

/// The preview of a post, as a dialog: "Post by {author} on {provider}".
pub(crate) fn preview_post_label(author: &str, provider: &str) -> String {
    template!("preview.post_label", "author" => author, "provider" => provider)
}

/// The preview of any other card: "{title}, {provider}".
pub(crate) fn preview_title_label(title: &str, provider: &str) -> String {
    template!("preview.title_label", "title" => title, "provider" => provider)
}

/// The preview's Close, spoken.
pub(crate) fn preview_close() -> &'static str {
    text!("preview.close")
}

/// Copy link's confirmation: "Link copied".
pub(crate) fn preview_copied() -> &'static str {
    text!("preview.copied")
}

/// "Copy text": copies the card's text and its quoted post's.
pub(crate) fn preview_copy_text() -> &'static str {
    text!("preview.copy_text")
}

/// Copy text's confirmation: "Text copied".
pub(crate) fn preview_text_copied() -> &'static str {
    text!("preview.text_copied")
}

/// A picture of a card's album, spoken: "Picture {i} of {n}. Open in the viewer".
pub(crate) fn preview_picture(number: usize, total: usize) -> String {
    template!(
        "preview.picture",
        "i" => number.to_string(),
        "n" => total.to_string()
    )
}

/// A picture with its text alternative, spoken: "Picture {i} of {n}: {alt}. Open in the
/// viewer" (the mock's wording).
pub(crate) fn preview_picture_alt(number: usize, total: usize, alt: &str) -> String {
    template!(
        "preview.picture_alt",
        "i" => number.to_string(),
        "n" => total.to_string(),
        "alt" => alt
    )
}

/// A card's album, spoken: "{n} pictures".
pub(crate) fn card_pictures(count: usize) -> String {
    plural!("card.pictures", u64::try_from(count).unwrap_or(u64::MAX))
}

/// An issue or pull request by its repository and number: "lumen/relay #482".
pub(crate) fn card_issue(repository: &str, number: u32) -> String {
    template!("card.issue", "repository" => repository, "number" => number.to_string())
}

/// An issue or pull request by its number alone: "#482".
pub(crate) fn card_number(number: u32) -> String {
    template!("card.number", "number" => number.to_string())
}

/// Two parts of one card line, in the order they are read: "14:01 · Today", "The Ledger · 6 min
/// read", "by yuki · 12 comments".
pub(crate) fn card_joined(first: &str, second: &str) -> String {
    template!("card.joined", "first" => first, "second" => second)
}

/// Over a community post's first picture when it has more: "1 of {n}".
pub(crate) fn card_one_of(total: usize) -> String {
    template!("card.one_of", "n" => total.to_string())
}

/// Whose a community post or an issue is: "by {author}".
pub(crate) fn card_by(author: &str) -> String {
    template!("card.by", "author" => author)
}

/// An issue's comments: "{n} comments".
pub(crate) fn card_comments(count: u64) -> String {
    plural!("card.comments", count)
}

/// A repository's last change: "Updated {when}".
pub(crate) fn card_updated(when: &str) -> String {
    template!("card.updated", "when" => when)
}

/// An article's reading time: "{n} min read".
pub(crate) fn card_min_read(minutes: u32) -> String {
    template!("card.min_read", "n" => minutes.to_string())
}

/// An issue's or pull request's state, on its pill.
pub(crate) fn card_state(state: CardState) -> &'static str {
    match state {
        CardState::Open => text!("card.state.open"),
        CardState::Merged => text!("card.state.merged"),
        CardState::Closed => text!("card.state.closed"),
        _ => text!("card.state.draft"),
    }
}
