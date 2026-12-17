//! A card's head row (`papo-link-cards-design.md` §4.1, §4.2, §4.4): what leads it (a post's
//! author picture, a community's round mark, an issue's state pill), a name at 600, the muted
//! words after it, which give way first, and at the row's end the provider with its letter
//! tile. Each part is left out when the card lacks it. Pure.

use papo_sdk::MediaSource;
use papo_sdk_ui::{CardKind, CardState, LinkCard};
use rune::{Color, El, el, icon, row, text};

use super::provider_marks::letter_tile;
use crate::design::{
    CARD_AUTHOR_PT, CARD_HEAD_GAP_PT, Look, PROVIDER_LINE_GAP_PT, RADIUS_CONTROL,
    STATE_PILL_GAP_PT, STATE_PILL_ICON_PT, STATE_PILL_PAD_PT, STATE_PILL_PT, STATE_PILL_RADIUS_PT,
    TYPE_BODY_STRONG, TYPE_CAPTION_STRONG, TYPE_SMALL, state_colours,
};
use crate::icons::{STATE_CLOSED, STATE_DRAFT, STATE_MERGED, STATE_OPEN};
use crate::media_store::MediaKey;
use crate::message_media::received::{MediaAt, MediaStyle};
use crate::strings;

/// The parts of a head row, in reading order.
pub(crate) struct Head {
    /// What leads the row: a picture, a mark or a pill.
    pub(crate) lead: Option<El>,
    /// The name at 600.
    pub(crate) name: Option<String>,
    /// The muted words after it (a handle, "by {author}", "owner/name #42").
    pub(crate) detail: Option<String>,
    /// The provider at the row's end, with its tile in this colour; none in Quick Preview,
    /// whose header names it.
    pub(crate) provider: Option<(String, Color)>,
}

/// The row: the lead, the name, the detail (giving way first), the provider at the end.
pub(crate) fn head_row(head: Head, look: &Look) -> El {
    let palette = look.palette;
    let mut line = row().w_full().items_center().gap(CARD_HEAD_GAP_PT);
    line = line.children(head.lead);
    if let Some(name) = head.name {
        line = line.child(
            text(name)
                .font(look.font(TYPE_BODY_STRONG))
                .color(palette.text_primary)
                .truncate()
                .min_w(0.0)
                .shrink(),
        );
    }
    // The detail takes what is left and is cut first; an empty one still pushes the provider
    // to the end.
    line = line.child(
        text(head.detail.unwrap_or_default())
            .font(look.font(TYPE_SMALL))
            .color(palette.text_muted)
            .truncate()
            .grow(1.0)
            .min_w(0.0),
    );
    if let Some((provider, tile)) = head.provider {
        line = line.child(
            row()
                .items_center()
                .gap(PROVIDER_LINE_GAP_PT)
                .child(letter_tile(&provider, tile))
                .child(
                    text(provider)
                        .font(look.font(TYPE_SMALL))
                        .color(palette.text_muted)
                        .truncate(),
                ),
        );
    }
    line
}

/// The provider a card names: its provider, else its page's host.
pub(crate) fn provider_name(card: &LinkCard) -> Option<String> {
    card.provider
        .clone()
        .or_else(|| card.page.as_ref().map(|page| page.host.clone()))
}

/// The author's picture as the server relays it, `side_pt` square: a rounded square for a
/// person (§4.1), round for a community (§4.2). Its box shows before the picture decodes, so
/// the row keeps its height.
pub(crate) fn author_picture(
    card: &LinkCard,
    at: MediaAt,
    side_pt: f32,
    style: &MediaStyle,
    look: &Look,
) -> Option<El> {
    let Some(MediaSource::EmbedAvatar { embed, revision }) = &card.details.avatar else {
        return None;
    };
    let radius = if card.kind == CardKind::CommunityPost {
        side_pt / 2.0
    } else {
        look.radius(RADIUS_CONTROL)
    };
    let key = MediaKey::embed_avatar(at.account, *embed, revision);
    let mut tile = el()
        .size(side_pt, side_pt)
        .radius(radius)
        .clip_rounded(radius)
        .fill(look.palette.surface_hover)
        .a11y_hidden();
    if let Some(image) = style.view.get(key).and_then(|shown| shown.picture(false)) {
        tile = tile.pixels_fit(image.pixels(), rune::SurfaceFit::Fill);
    }
    Some(tile)
}

/// The side a card's author picture is decoded at: a repository's thumbnail (§4.3), else
/// Quick Preview's, the larger of the head row's and the preview's, so both stay sharp.
pub(crate) fn author_picture_side(card: &LinkCard) -> f32 {
    if card.kind == CardKind::Repository {
        crate::design::REPO_THUMB_PT
    } else {
        crate::design::READER_AUTHOR_PT.max(CARD_AUTHOR_PT)
    }
}

/// An issue's or pull request's state pill (§4.4): its icon and word in the state's colour on
/// its tint, 22 tall.
pub(crate) fn state_pill(state: CardState, look: &Look) -> El {
    let colours = state_colours(state, &look.palette);
    let glyph = match state {
        CardState::Open => &STATE_OPEN,
        CardState::Merged => &STATE_MERGED,
        CardState::Closed => &STATE_CLOSED,
        _ => &STATE_DRAFT,
    };
    row()
        .h(STATE_PILL_PT)
        .items_center()
        .gap(STATE_PILL_GAP_PT)
        .pl(STATE_PILL_PAD_PT.0)
        .pr(STATE_PILL_PAD_PT.1)
        .radius(STATE_PILL_RADIUS_PT)
        .fill(colours.fill)
        .child(
            icon(glyph, STATE_PILL_ICON_PT)
                .color(colours.ink)
                .a11y_hidden(),
        )
        .child(
            text(strings::card_state(state))
                .font(look.font(TYPE_CAPTION_STRONG))
                .color(colours.ink),
        )
}
