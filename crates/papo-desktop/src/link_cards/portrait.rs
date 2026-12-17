//! The portrait tile (`papo-link-cards-design.md` §4.8): a card whose one picture or clip is
//! 3 : 4 or taller draws it as a tile at its left, and beside it, from the top, who posted it
//! (else the provider line and the title at 600), its text in the whole lines that fit, Read
//! more when the text is cut, and the time. The card is as tall as the tile, decided from the
//! size the server sent. A column narrower than 120 stacks the card instead: the tile, then the
//! same parts under it, the text at its kind's lines.
//!
//! Which cards tile and the tile's box are the SDK's (`LinkCard::tile_box`); the column's
//! measures are here, and [`super::more::has_more`] reads the same plan so Read more and the
//! menus' Preview agree. A press on the tile opens the viewer; nothing plays inside it.

use papo_sdk_ui::{
    CardKind, CardVideo, LinkCard, MediaBounds, MediaBox, MediaFit, tile_beside, tile_body_lines,
};
use rune::text::measure_lines;
use rune::{El, col, el, row, text};

use super::drawing::Drawing;
use super::head::{Head, author_picture, head_row, provider_name};
use super::more::{body_font, row_text};
use super::provider_marks::provider_line;
use super::{clip_of, dates};
use crate::design::{
    CARD_AUTHOR_PT, CARD_TILE_GAP_PT, Look, MESSAGE_BLOCK_GAP, RADIUS_CARD, READ_MORE_PT,
    TYPE_BODY_STRONG, TYPE_CAPTION, TYPE_SMALL,
};
use crate::message_media::inner_edge;
use crate::message_media::received::picture_cell;
use crate::message_media::video::{self, VideoCell};
use crate::playback::PlaybackFailure;
use crate::strings;
use crate::timeline::TimelineHost;
use crate::video_store::Reading;

/// The most lines a title takes beside a tile.
const TILE_TITLE_LINES: usize = 2;

/// A card's tile and what sits beside it.
pub(crate) struct Tile {
    /// The tile's box, cropped to fill.
    pub(crate) boxed: MediaBox,
    /// The other parts sit beside it; else the card stacks.
    pub(crate) beside: bool,
    /// The column beside the tile's width.
    column_pt: f32,
    /// The text's lines beside the tile.
    body_lines: u32,
    /// The text, at those lines, is cut.
    body_cut: bool,
}

impl Tile {
    /// The tile of `card` whose parts may take `bounds` (Embed size in the card's column, as
    /// `super::picture_bounds` gives it), `tile_width_pt` wide; `offers` is whether its surface
    /// shows Read more. `None` when the card keeps its media under the text.
    pub(crate) fn of(
        card: &LinkCard,
        bounds: MediaBounds,
        tile_width_pt: f32,
        offers: bool,
        look: &Look,
    ) -> Option<Tile> {
        let boxed = card.tile_box(tile_width_pt, bounds)?;
        let beside = tile_beside(bounds.max_width_pt, boxed.width_pt, CARD_TILE_GAP_PT);
        let column_pt = if beside {
            bounds.max_width_pt - boxed.width_pt - CARD_TILE_GAP_PT
        } else {
            bounds.max_width_pt
        };
        let mut tile = Tile {
            boxed,
            beside,
            column_pt,
            body_lines: card.kind.body_lines(),
            body_cut: false,
        };
        if beside {
            tile.fit_text(card, offers, look);
        } else if let Some(value) = card.description.as_deref() {
            // Stacked, the text takes its kind's lines at the card's width.
            let font = look.font(body_font(card.kind));
            let drawn = measure_lines(value, font, Some(column_pt.max(1.0))).len();
            tile.body_cut = drawn > tile.body_lines as usize;
        }
        Some(tile)
    }

    /// The whole lines of text that fit beside the tile, under the head and over the time,
    /// leaving Read more its line when the card has more to show.
    fn fit_text(&mut self, card: &LinkCard, offers: bool, look: &Look) {
        let gap = look.space(MESSAGE_BLOCK_GAP);
        let mut taken = 0.0;
        let mut parts = 0.0_f32;
        let head = head_height(card, self.column_pt, look);
        if head > 0.0 {
            taken += head;
            parts += 1.0;
        }
        if has_time(card) {
            taken += look.font(TYPE_CAPTION).line_height;
            parts += 1.0;
        }
        let Some(value) = card.description.as_deref() else {
            self.body_lines = 0;
            return;
        };
        // The text is a part too: one gap before each part after the first.
        let free = self.boxed.height_pt - taken - parts * gap;
        let font = look.font(body_font(card.kind));
        let drawn = measure_lines(value, font, Some(self.column_pt.max(1.0))).len();
        let fits = tile_body_lines(free, font.line_height);
        self.body_cut = drawn > fits as usize;
        self.body_lines = fits;
        if offers && self.has_more(card) {
            self.body_lines = tile_body_lines(free - READ_MORE_PT - gap, font.line_height);
        }
    }

    /// Whether a card drawn with its tile, beside or stacked, holds more than it shows: its text
    /// is cut, or it has what the tile's parts leave out (`LinkCard::can_preview_with_tile`).
    pub(crate) fn has_more(&self, card: &LinkCard) -> bool {
        card.can_preview_with_tile(self.body_cut)
    }
}

/// The card's parts with its tile: the tile and the column beside it as one part, or, when the
/// column would be too narrow, the tile and the same parts under it.
pub(crate) fn parts<S: TimelineHost>(drawing: &Drawing<'_>, tile: &Tile) -> Vec<El> {
    let tile_el = media::<S>(drawing, tile.boxed);
    if !tile.beside {
        return std::iter::once(tile_el)
            .chain(column_parts::<S>(drawing, tile))
            .collect();
    }
    let look = drawing.look;
    let column = col()
        .grow(1.0)
        .min_w(0.0)
        .gap(look.space(MESSAGE_BLOCK_GAP))
        .children(column_parts::<S>(drawing, tile));
    vec![
        row()
            .w_full()
            .items_start()
            .gap(CARD_TILE_GAP_PT)
            .child(tile_el)
            .child(column),
    ]
}

/// Who posted it, the text at the lines it has, Read more when it is cut, the time.
fn column_parts<S: TimelineHost>(drawing: &Drawing<'_>, tile: &Tile) -> Vec<El> {
    let look = drawing.look;
    let mut parts = head::<S>(drawing, tile);
    if let Some(value) = drawing.card.description.as_deref()
        && tile.body_lines > 0
    {
        let font = body_font(drawing.card.kind);
        let shown = row_text(value, font, tile.body_lines, tile.column_pt, look);
        let ink = if drawing.card.kind == CardKind::Post {
            look.palette.text_primary
        } else {
            look.palette.text_secondary
        };
        parts.push(
            text(shown)
                .font(look.font(font))
                .color(ink)
                .max_lines(tile.body_lines as usize)
                .w_full(),
        );
    }
    parts.extend(drawing.read_more::<S>());
    parts.extend(time(drawing));
    parts
}

/// The tile: the card's one picture (a post's gallery picture, else its own) or its
/// relayed clip's first frame, which opens the viewer.
fn media<S: TimelineHost>(drawing: &Drawing<'_>, boxed: MediaBox) -> El {
    let (at, preview, card, style, look) = (
        drawing.at,
        drawing.preview,
        drawing.card,
        drawing.style,
        drawing.look,
    );
    // Exactly its reserved size: beside the column it neither grows nor gives way.
    let base = el()
        .size(boxed.width_pt, boxed.height_pt)
        .shrink_by(0.0)
        .radius(look.radius(RADIUS_CARD))
        .clip_rounded(look.radius(RADIUS_CARD));
    if let Some((key, CardVideo::Clip { .. })) = clip_of(at.account, preview) {
        let gone = style
            .videos
            .get(key)
            .is_some_and(|shown| shown.reading == Reading::Failed(PlaybackFailure::Gone));
        if gone {
            return super::refused::refused_clip::<S>(base, at, preview, style, look);
        }
        let cell = VideoCell {
            at,
            key,
            fit: MediaFit::Fill,
            hidden: false,
        };
        let mut clip = video::album_cell::<S>(base, &cell, style, look);
        let length = style.videos.get(key).and_then(|shown| match shown.reading {
            Reading::Read(info) => info.duration_ms,
            _ => None,
        });
        if let Some(length_ms) = length {
            let author = card
                .details
                .author_name
                .as_deref()
                .or(card.author.as_deref());
            clip = clip.label(strings::card_video_label(
                author,
                &strings::clock(length_ms),
            ));
        }
        return clip.child(inner_edge(look));
    }
    if card.row_picture_count() == 1 {
        return super::gallery::tile_cell::<S>(at, card, base, style, look);
    }
    let shown = super::view::shown_picture(at, preview);
    picture_cell::<S>(base, at, &shown, MediaFit::Fill, 0, style, look).child(inner_edge(look))
}

/// Who posted it, on one row; else the provider line and the title at 600, two lines at most.
fn head<S: TimelineHost>(drawing: &Drawing<'_>, tile: &Tile) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    if let Some(name) = head_name(card) {
        return vec![head_row(
            Head {
                lead: author_picture(card, drawing.at, CARD_AUTHOR_PT, drawing.style, look),
                name: Some(name),
                detail: head_detail(card),
                provider: provider_name(card).map(|name| (name, drawing.rule)),
            },
            look,
        )];
    }
    let mut parts: Vec<El> = provider_line(card, drawing.rule, look)
        .into_iter()
        .collect();
    if let Some(title) = &card.title {
        let lines = title_lines(title, tile.column_pt, look);
        parts.push(
            drawing
                .title::<S>(title, TYPE_BODY_STRONG)
                .max_lines(lines.max(1)),
        );
    }
    parts
}

/// The name a head row leads with: a post's author, a community post's community.
fn head_name(card: &LinkCard) -> Option<String> {
    match card.kind {
        CardKind::Post => card
            .details
            .author_name
            .clone()
            .or_else(|| card.details.author_handle.clone()),
        CardKind::CommunityPost => card.details.community.clone(),
        _ => None,
    }
}

/// The muted words after the name: a post's handle (unless it is the name), "by {author}".
fn head_detail(card: &LinkCard) -> Option<String> {
    match card.kind {
        CardKind::Post if card.details.author_name.is_some() => card.details.author_handle.clone(),
        CardKind::CommunityPost => card.author.as_deref().map(strings::card_by),
        _ => None,
    }
}

/// How tall the head is at `column_pt`.
fn head_height(card: &LinkCard, column_pt: f32, look: &Look) -> f32 {
    if head_name(card).is_some() {
        // The picture, or the name's line when the text size makes it taller.
        return CARD_AUTHOR_PT.max(look.font(TYPE_BODY_STRONG).line_height);
    }
    let gap = look.space(MESSAGE_BLOCK_GAP);
    let provider = card.provider.is_some() || card.author.is_some();
    let mut height = if provider {
        look.font(TYPE_SMALL).line_height
    } else {
        0.0
    };
    if let Some(title) = &card.title {
        if provider {
            height += gap;
        }
        #[expect(clippy::cast_precision_loss, reason = "at most two lines")]
        let lines = title_lines(title, column_pt, look) as f32;
        height += lines * look.font(TYPE_BODY_STRONG).line_height;
    }
    height
}

/// The lines the title takes at `column_pt`, at most [`TILE_TITLE_LINES`].
fn title_lines(title: &str, column_pt: f32, look: &Look) -> usize {
    measure_lines(title, look.font(TYPE_BODY_STRONG), Some(column_pt.max(1.0)))
        .len()
        .min(TILE_TITLE_LINES)
}

/// Whether the card has a time line: its post's time when it reads, else its footer.
fn has_time(card: &LinkCard) -> bool {
    card.details
        .published_at
        .as_deref()
        .is_some_and(dates::reads)
        || card.footer.is_some()
}

/// The time, in `type.caption` and `text.muted`: the post's, else the footer.
fn time(drawing: &Drawing<'_>) -> Option<El> {
    let card = drawing.card;
    let words = card
        .details
        .published_at
        .as_deref()
        .and_then(|instant| dates::published(instant, drawing.style))
        .or_else(|| card.footer.clone())?;
    Some(
        text(words)
            .font(drawing.look.font(TYPE_CAPTION))
            .color(drawing.look.palette.text_muted)
            .truncate(),
    )
}
