//! Text shared by a card row and its reader. Only row text without a reader allows selection.

use super::{CardPress, view::card_key};
use crate::design::{
    CARD_MORE_PT, CARD_QUOTE_PAD_PT, FOCUS_RING_PT, Look, PILL_OUTLINE_PT, RADIUS_CARD,
    RADIUS_CONTROL, SPACE_SM, TYPE_BODY, TYPE_BODY_STRONG, TYPE_CAPTION, TYPE_CODE, TYPE_READER,
    TYPE_SMALL, TYPE_SMALL_MEDIUM,
};
use crate::message_media::received::MediaAt;
use crate::timeline::{TimelineHost, TimelineKey, content::Press};
use crate::{icons, strings};
use papo_sdk_ui::{CardKind, CardState, LinkCard};
use rune::{Color, El, Link, Span, Tx, col, icon, rich, row, text};

pub(crate) fn headline(card: &LinkCard) -> Option<&str> {
    match card.kind {
        CardKind::Post
            if card.details.author_name.is_some() || card.details.author_handle.is_some() =>
        {
            None
        }
        CardKind::Repository => card.details.repository.as_deref().or(card.title.as_deref()),
        _ => card.title.as_deref(),
    }
}

pub(super) fn status(card: &LinkCard, look: &Look) -> Option<(&'static str, Color)> {
    let p = look.palette;
    match card.details.state? {
        CardState::Open => Some((strings::embed_open(), p.success)),
        CardState::Closed => Some((strings::embed_closed(), p.danger)),
        CardState::Draft => Some((strings::embed_draft(), p.text_muted)),
        CardState::Merged => Some((strings::embed_merged(), crate::design::merged_ink())),
        _ => None,
    }
}

pub(crate) fn attribution(
    card: &LinkCard,
    rule: Color,
    at: MediaAt,
    style: &crate::message_media::received::MediaStyle,
    look: &Look,
) -> Option<El> {
    let d = &card.details;
    let name = d.author_name.as_ref().or(d.community.as_ref());
    let badge = status(card, look);
    if d.avatar.is_none()
        && name.is_none()
        && d.author_handle.is_none()
        && badge.is_none()
        && d.repository.is_none()
        && d.reading_minutes.is_none()
    {
        return super::provider_marks::provider_line(card, rule, look);
    }
    let p = look.palette;
    let mut line = row().items_center().w_full().gap(look.space(SPACE_SM));
    if let Some((state, _)) = badge {
        line = line.child(
            row()
                .h(CARD_MORE_PT)
                .center()
                .px(look.space(SPACE_SM))
                .radius(CARD_MORE_PT / 2.0)
                .fill(rule.alpha(0.14))
                .child(
                    text(state)
                        .font(look.font(TYPE_SMALL_MEDIUM))
                        .color(p.text_primary),
                ),
        );
    }
    if let Some(papo_sdk::MediaSource::EmbedAvatar { embed, revision }) = &d.avatar {
        let key = crate::media_store::MediaKey::embed_avatar(at.account, *embed, revision);
        let side = super::gallery::avatar_side(card);
        let radius = if d.community.is_some() {
            side / 2.0
        } else {
            look.radius(RADIUS_CONTROL)
        };
        let mut tile = rune::el()
            .size(side, side)
            .clip_rounded(radius)
            .fill(p.surface_sidebar)
            .a11y_hidden();
        if let Some(image) = style.view.get(key).and_then(|shown| shown.picture(false)) {
            tile = tile.pixels_fit(image.pixels(), rune::SurfaceFit::Fill);
        }
        line = line.child(tile);
    }
    if let Some(name) = name {
        line = line.child(
            text(name.clone())
                .font(look.font(TYPE_BODY_STRONG))
                .color(p.text_primary)
                .truncate(),
        );
    }
    let mut info = Vec::new();
    if let Some(handle) = &d.author_handle {
        info.push(handle.clone());
    }
    if card.kind != CardKind::Repository
        && let Some(repo) = &d.repository
    {
        info.push(repo.clone());
    }
    if let Some(n) = d.number {
        info.push(format!("#{n}"));
    }
    if let Some(author) = &card.author
        && d.author_name.is_none()
        && Some(author) != name
    {
        info.push(author.clone());
    }
    if let Some(n) = d.reading_minutes {
        info.push(strings::embed_minutes(n));
    }
    line = line.child(
        text(info.join(" · "))
            .font(look.font(TYPE_SMALL))
            .color(p.text_muted)
            .grow(1.0)
            .min_w(0.0)
            .truncate(),
    );
    if let Some(provider) = &card.provider {
        line = line
            .child(super::provider_marks::letter_tile(provider, rule))
            .child(
                text(provider.clone())
                    .font(look.font(TYPE_SMALL))
                    .color(p.text_muted)
                    .truncate(),
            );
    }
    Some(line)
}

pub(crate) fn footer(card: &LinkCard, look: &Look) -> Option<El> {
    let d = &card.details;
    let mut parts = Vec::new();
    if card.video.is_some()
        && let Some(seconds) = d.duration_seconds
    {
        parts.push(strings::clock(u64::from(seconds) * 1000));
    }
    if let Some(language) = &d.language {
        parts.push(language.clone());
    }
    if let Some(n) = d.stars {
        parts.push(format!("★ {n}"));
    }
    if let Some(license) = &d.license {
        parts.push(license.clone());
    }
    if let Some(n) = d.comments {
        parts.push(strings::embed_comments(n));
    }
    parts.extend(d.labels.iter().cloned());
    if let Some(date) = d.published_at.as_ref().or(d.updated_at.as_ref())
        && let Some(day) = date.split('T').next()
    {
        parts.push(day.to_owned());
    }
    if let Some(value) = &card.footer {
        parts.push(value.clone());
    }
    (!parts.is_empty()).then(|| {
        text(parts.join(" · "))
            .font(look.font(TYPE_CAPTION))
            .color(look.palette.text_muted)
            .w_full()
            .selectable(!card.opens_preview())
    })
}

/// URLs stay visible exactly as received. Activation follows message link routing.
pub(crate) fn prose<S: TimelineHost>(value: &str, at: MediaAt, look: &Look) -> El {
    let ink = look.palette.link;
    let mut spans = Vec::new();
    let mut links = Vec::new();
    let mut start = 0;
    for segment in value.split_inclusive(char::is_whitespace) {
        let token = segment
            .trim_end()
            .trim_end_matches(['.', ',', ')', '!', ':', ';', '?']);
        if (token.starts_with("https://") || token.starts_with("http://"))
            && url::Url::parse(token).is_ok_and(|url| url.has_host())
        {
            let end = start + token.len();
            spans.push(Span::new(start, end).color(ink));
            links.push(
                Link::new(start..end, Press::Url(token.to_owned()).id()).help(token.to_owned()),
            );
        }
        start += segment.len();
    }
    let mut node = rich(value.to_owned(), spans)
        .w_full()
        .wrap_anywhere()
        .font(look.font(TYPE_READER))
        .color(look.palette.text_primary)
        .selectable(true)
        .selection_color(look.palette.text_selection);
    if !links.is_empty() {
        for link in links {
            node = node.link(link);
        }
        node = node.on_link(move |host: &mut S, id: &str, tx| {
            if let Some(press) = Press::parse(id) {
                host.content_pressed(
                    TimelineKey {
                        account: at.account,
                        channel: at.channel,
                    },
                    at.message,
                    press,
                    tx,
                );
            }
        });
    }
    node
}

pub(super) fn row_body<S: TimelineHost>(
    card: &LinkCard,
    at: MediaAt,
    width: f32,
    interactive: bool,
    look: &Look,
) -> El {
    let (font, color) = match card.kind {
        CardKind::Post => (TYPE_BODY, look.palette.text_primary),
        CardKind::Repository => (TYPE_CODE, look.palette.text_muted),
        _ => (TYPE_SMALL, look.palette.text_secondary),
    };
    let limit = card.kind.body_lines() as usize;
    let mut group = col().w_full();
    if let Some(value) = &card.description {
        let words = if interactive && !card.opens_preview() {
            prose::<S>(value, at, look)
        } else {
            text(value.clone())
                .w_full()
                .wrap_anywhere()
                .max_lines(limit)
        };
        group = group.child(words.font(look.font(font)).color(color));
    }
    if !interactive || !card.opens_preview() {
        return group;
    }
    let body = card.description.as_deref().is_some_and(|s| {
        text::measure_lines_with(
            s,
            look.font(font),
            Some(width),
            text::RichLayoutOptions::new().wrap_anywhere(),
        )
        .len()
            > limit
    });
    let quote = card
        .details
        .quote
        .as_ref()
        .and_then(|q| q.text.as_deref())
        .is_some_and(|s| {
            text::measure_lines_with(
                s,
                look.font(TYPE_SMALL),
                Some((width - 2.0 * CARD_QUOTE_PAD_PT).max(1.0)),
                text::RichLayoutOptions::new().wrap_anywhere(),
            )
            .len()
                > LinkCard::QUOTE_LINES as usize
        });
    if card.can_preview(body, quote) {
        group = group.child(
            row()
                .key(format!("{}-more", card_key(at)))
                .h(CARD_MORE_PT)
                .items_center()
                .child(
                    text(strings::embed_read_more())
                        .font(look.font(TYPE_SMALL_MEDIUM))
                        .color(look.palette.link),
                )
                .child(icon(&icons::CHEVRON_RIGHT, CARD_MORE_PT * 0.65).color(look.palette.link)),
        );
    }
    let embed = card.embed;
    let label = card.details.author_name.as_deref().map_or_else(
        || strings::embed_quick_preview().to_owned(),
        strings::embed_read_by,
    );
    group
        .key(format!("{}-body", card_key(at)))
        .radius(look.radius(RADIUS_CONTROL))
        .hover(look.palette.surface_hover)
        .role("button")
        .label(label)
        .focusable(true)
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .on_press(move |host: &mut S, tx: &mut Tx| {
            host.card_pressed(at, CardPress::QuickPreview(embed), tx);
        })
}

pub(crate) fn quotation<S: TimelineHost>(
    card: &LinkCard,
    at: MediaAt,
    reader: bool,
    interactive: bool,
    look: &Look,
) -> Option<El> {
    let q = card.details.quote.as_ref()?;
    let mut block = col()
        .w_full()
        .gap(look.space(SPACE_SM))
        .px(CARD_QUOTE_PAD_PT)
        .py(look.space(SPACE_SM))
        .radius(look.radius(RADIUS_CARD))
        .fill(look.palette.surface_sidebar)
        .border(PILL_OUTLINE_PT, look.palette.line_subtle);
    let names = [q.author_name.as_deref(), q.author_handle.as_deref()]
        .into_iter()
        .flatten()
        .collect::<Vec<_>>()
        .join(" ");
    if !names.is_empty() {
        block = block.child(
            text(names)
                .font(look.font(TYPE_SMALL_MEDIUM))
                .color(look.palette.text_primary)
                .truncate()
                .selectable(reader),
        );
    }
    if let Some(value) = &q.text {
        let words = if reader {
            prose::<S>(value, at, look).font(look.font(TYPE_BODY))
        } else {
            text(value.clone())
                .wrap_anywhere()
                .w_full()
                .font(look.font(TYPE_SMALL))
                .max_lines(LinkCard::QUOTE_LINES as usize)
        };
        block = block.child(words.color(look.palette.text_secondary));
    }
    if !reader && interactive && card.opens_preview() {
        let embed = card.embed;
        block = block
            .role("button")
            .label(strings::embed_quick_preview())
            .hover(look.palette.surface_hover)
            .on_press(move |host: &mut S, tx: &mut Tx| {
                host.card_pressed(at, CardPress::QuickPreview(embed), tx);
            });
    }
    Some(block)
}
