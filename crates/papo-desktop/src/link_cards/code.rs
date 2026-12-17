//! A repository and an issue or pull request in their rows (`papo-link-cards-design.md` §4.3,
//! §4.4).
//!
//! A repository reads like a file card: the provider line, "owner / name" at 600 with the
//! slash muted (the page's link), its description in mono, the owner's picture as a 56 pt
//! thumbnail at the end of those rows, and a meta row (the language with its dot, the stars,
//! the licence, when it last changed). An issue leads with its state: the pill, "owner/name
//! #42" in `text.muted`, the provider at the end; then the title at 600, its text, and a meta
//! row of "by {author} · {n} comments" and the labels as neutral chips. The rule takes the
//! state's colour (`drawing::rule_of`). Every part is left out when the server does not send it.
//! Pure.

use papo_sdk_ui::LinkCard;
use rune::{El, Span, col, el, icon, row, text};

use super::dates;
use super::drawing::Drawing;
use super::head::{Head, author_picture, head_row, provider_name, state_pill};
use super::provider_marks::named_line;
use crate::design::{
    LABEL_CHIP_PAD_PT, LABEL_CHIP_PT, LANGUAGE_DOT_PT, Look, META_GAP_PT, META_ICON_PT,
    META_ITEM_GAP_PT, PILL_OUTLINE_PT, RADIUS_CONTROL, REPO_THUMB_PT, SPACE_LG, TYPE_BODY_STRONG,
    TYPE_CAPTION,
};
use crate::icons::STAR;
use crate::strings;
use crate::timeline::TimelineHost;

/// A repository's parts.
pub(super) fn repository<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    let mut first_rows = col()
        .grow(1.0)
        .min_w(0.0)
        .gap(look.space(crate::design::MESSAGE_BLOCK_GAP));
    if let Some(provider) = provider_name(card) {
        first_rows = first_rows.child(named_line(provider, drawing.rule, look));
    }
    if let Some(name) = card.details.repository.as_ref().or(card.title.as_ref()) {
        first_rows = first_rows.child(repository_name::<S>(drawing, name));
    }
    first_rows = first_rows.children(drawing.body(look.palette.text_muted));
    let thumbnail = thumbnail::<S>(drawing);
    let mut parts = vec![
        row()
            .w_full()
            .items_start()
            .gap(look.space(SPACE_LG))
            .child(first_rows)
            .children(thumbnail),
    ];
    parts.extend(drawing.read_more::<S>());
    parts.extend(repository_meta(drawing));
    parts
}

/// The owner's picture at the end of the first rows: the author picture when the server names
/// one, else the card's own relayed picture (the server sends a repository owner's avatar as
/// the card's thumbnail), cropped into the 56 pt box.
fn thumbnail<S: TimelineHost>(drawing: &Drawing<'_>) -> Option<El> {
    let look = drawing.look;
    if let Some(picture) =
        author_picture(drawing.card, drawing.at, REPO_THUMB_PT, drawing.style, look)
    {
        return Some(picture);
    }
    drawing.card.picture.as_ref()?;
    let shown = super::view::shown_picture(drawing.at, drawing.preview);
    let base = el()
        .size(REPO_THUMB_PT, REPO_THUMB_PT)
        .radius(look.radius(RADIUS_CONTROL))
        .clip_rounded(look.radius(RADIUS_CONTROL));
    Some(crate::message_media::received::picture_cell::<S>(
        base,
        drawing.at,
        &shown,
        papo_sdk_ui::MediaFit::Fill,
        0,
        drawing.style,
        look,
    ))
}

/// Whether a repository card shares its first rows with the owner's picture.
pub(crate) fn has_thumbnail(card: &LinkCard) -> bool {
    card.details.avatar.is_some() || card.picture.is_some()
}

/// "owner / name" at 600, its slash in `text.muted`, as the page's link.
fn repository_name<S: TimelineHost>(drawing: &Drawing<'_>, name: &str) -> El {
    let palette = drawing.look.palette;
    let Some((owner, project)) = name.split_once('/') else {
        return drawing.title::<S>(name, TYPE_BODY_STRONG);
    };
    let words = format!("{} / {}", owner.trim(), project.trim());
    let slash = owner.trim().len();
    let spans = vec![
        Span::new(0, slash).color(palette.text_primary),
        Span::new(slash, slash + 3).color(palette.text_muted),
        Span::new(slash + 3, words.len()).color(palette.text_primary),
    ];
    super::drawing::title_text::<S>(
        drawing.at,
        drawing.card,
        &words,
        spans,
        TYPE_BODY_STRONG,
        drawing.style.interactive,
        drawing.look,
    )
}

/// A repository's meta row: the language with its dot, the stars, the licence, "Updated
/// {when}".
pub(super) fn repository_meta(drawing: &Drawing<'_>) -> Option<El> {
    let details = &drawing.card.details;
    let look = drawing.look;
    let mut items = Vec::new();
    if let Some(language) = &details.language {
        let dot = el()
            .size(LANGUAGE_DOT_PT, LANGUAGE_DOT_PT)
            .radius(LANGUAGE_DOT_PT / 2.0)
            .fill(drawing.rule)
            .a11y_hidden();
        items.push(meta_item(Some(dot), language.clone(), look));
    }
    if let Some(stars) = details.stars {
        let star = icon(&STAR, META_ICON_PT)
            .color(look.palette.text_muted)
            .a11y_hidden();
        items.push(meta_item(Some(star), stars.to_string(), look));
    }
    if let Some(license) = &details.license {
        items.push(meta_item(None, license.clone(), look));
    }
    let updated = details
        .updated_at
        .as_deref()
        .and_then(|instant| dates::updated(instant, drawing.style));
    if let Some(updated) = updated {
        items.push(meta_item(None, updated, look));
    }
    meta_row(items)
}

/// An issue's or pull request's parts.
pub(super) fn issue<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    let mut parts = vec![head_row(
        Head {
            lead: card.details.state.map(|state| state_pill(state, look)),
            name: None,
            detail: reference(card),
            provider: provider_name(card).map(|name| (name, drawing.rule)),
        },
        look,
    )];
    if let Some(title) = &card.title {
        parts.push(drawing.title::<S>(title, TYPE_BODY_STRONG));
    }
    parts.extend(drawing.body(look.palette.text_secondary));
    parts.extend(drawing.read_more::<S>());
    parts.extend(issue_meta(card, look));
    parts
}

/// An issue's repository and number: "lumen/relay #482", either alone when the other is
/// missing.
pub(super) fn reference(card: &LinkCard) -> Option<String> {
    let details = &card.details;
    match (&details.repository, details.number) {
        (Some(repository), Some(number)) => Some(strings::card_issue(repository, number)),
        (Some(repository), None) => Some(repository.clone()),
        (None, Some(number)) => Some(strings::card_number(number)),
        (None, None) => None,
    }
}

/// "by {author} · {n} comments", then the labels as neutral chips; the site's label colours
/// are not used (§4.4).
pub(super) fn issue_meta(card: &LinkCard, look: &Look) -> Option<El> {
    let by = card.author.as_deref().map(strings::card_by);
    // None yet is no news: the count shows from the first comment.
    let comments = card
        .details
        .comments
        .filter(|count| *count > 0)
        .map(strings::card_comments);
    let words = match (by, comments) {
        (Some(by), Some(comments)) => Some(strings::card_joined(&by, &comments)),
        (by, comments) => by.or(comments),
    };
    let mut items: Vec<El> = words
        .map(|words| meta_item(None, words, look))
        .into_iter()
        .collect();
    items.extend(card.details.labels.iter().map(|label| chip(label, look)));
    meta_row(items)
}

/// A label chip: 20 tall, a `line.pill` edge, its name in `type.caption`.
fn chip(label: &str, look: &Look) -> El {
    row()
        .h(LABEL_CHIP_PT)
        .items_center()
        .px(LABEL_CHIP_PAD_PT)
        .radius(LABEL_CHIP_PT / 2.0)
        .border(PILL_OUTLINE_PT, look.palette.line_pill)
        .child(
            text(label.to_owned())
                .font(look.font(TYPE_CAPTION))
                .color(look.palette.text_secondary),
        )
}

/// One item of a meta row: its mark, then its words in `type.caption`, `text.muted`.
fn meta_item(mark: Option<El>, words: String, look: &Look) -> El {
    row()
        .items_center()
        .gap(META_ITEM_GAP_PT)
        .children(mark)
        .child(
            text(words)
                .font(look.font(TYPE_CAPTION))
                .color(look.palette.text_muted),
        )
}

/// A meta row: its items `META_GAP_PT` apart, wrapping onto another line (as far below) when
/// the card is narrow; none without items.
fn meta_row(items: Vec<El>) -> Option<El> {
    (!items.is_empty()).then(|| {
        row()
            .w_full()
            .items_center()
            .flex_wrap()
            .gap(META_GAP_PT)
            .children(items)
    })
}
