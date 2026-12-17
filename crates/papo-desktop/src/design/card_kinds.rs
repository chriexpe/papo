//! The measures of link cards by kind and of Quick Preview (`papo-link-cards-design.md`
//! §2–§4, starting values from its mock): Read more, a post's head row and quoted post, an
//! issue's state pill and label chips, a repository's thumbnail and meta row, a track's bar, the
//! "1 of n" badge, and the preview panel. Colours are the palette's; a state's colours are
//! fitted here, on the same floors as the other colours.

use papo_sdk_ui::CardState;
use rune::{Color, TextStyle};

use super::colour::mix_oklab;
use super::floors::pill_ink;
use super::{Font, Palette, TYPE_BODY_PT, WEIGHT_REGULAR, card_rule};

/// Read more's line (§2): its height and its chevron.
pub(crate) const READ_MORE_PT: f32 = 22.0;
pub(crate) const READ_MORE_ICON_PT: f32 = 14.0;
/// Between Read more's word and its chevron.
pub(crate) const READ_MORE_GAP_PT: f32 = 2.0;

/// A post's author picture in its head row (§4.1: 20 to 22), a rounded square; a community's
/// mark is the same size, round.
pub(crate) const CARD_AUTHOR_PT: f32 = 22.0;
/// The quoted post's padding: top and bottom, start and end (§4.1: 8 / 10).
pub(crate) const CARD_QUOTE_PAD_PT: (f32, f32) = (8.0, 10.0);
/// Between a head row's parts.
pub(crate) const CARD_HEAD_GAP_PT: f32 = 6.0;

/// An issue's state pill (§4.4): its height, its padding at the icon's side and at the word's,
/// its icon, the gap between them, its corner, and how much of the state's colour its fill
/// takes over the message list.
pub(crate) const STATE_PILL_PT: f32 = 22.0;
pub(crate) const STATE_PILL_PAD_PT: (f32, f32) = (6.0, 8.0);
pub(crate) const STATE_PILL_ICON_PT: f32 = 13.0;
pub(crate) const STATE_PILL_GAP_PT: f32 = 5.0;
pub(crate) const STATE_PILL_RADIUS_PT: f32 = 7.0;
pub(crate) const STATE_PILL_FILL_SHARE: f32 = 0.16;
/// An issue's label chip (§4.4): its height and its side padding.
pub(crate) const LABEL_CHIP_PT: f32 = 20.0;
pub(crate) const LABEL_CHIP_PAD_PT: f32 = 8.0;

/// A repository's owner picture at the end of its first rows (§4.3).
pub(crate) const REPO_THUMB_PT: f32 = 56.0;
/// A meta row (§4.3, §4.4): the gap between its items, a language's dot and an item's icon.
pub(crate) const META_GAP_PT: f32 = 12.0;
pub(crate) const META_ITEM_GAP_PT: f32 = 4.0;
pub(crate) const LANGUAGE_DOT_PT: f32 = 9.0;
pub(crate) const META_ICON_PT: f32 = 13.0;

/// A track's bar (§4.6): its cover, its padding, and the thin progress line.
pub(crate) const TRACK_COVER_PT: f32 = 56.0;
pub(crate) const TRACK_PAD_PT: f32 = 8.0;
pub(crate) const TRACK_LINE_PT: f32 = 2.0;

/// "1 of {n}" over a community post's picture (§4.2): its inset from the top right corner.
pub(crate) const PICTURE_COUNT_INSET_PT: f32 = 8.0;

/// Quick Preview on the desktop (§3.3): its width, the room a side needs, its share of the
/// conversation's height, its header row, the favicon there, the body's padding (top and
/// bottom, start and end), the gap between its blocks and the inset from the conversation.
pub(crate) const READER_WIDTH_PT: f32 = 440.0;
pub(crate) const READER_MIN_SIDE_PT: f32 = 320.0;
pub(crate) const READER_HEIGHT_SHARE: f32 = 0.7;
pub(crate) const READER_HEADER_PT: f32 = 44.0;
pub(crate) const READER_FAVICON_PT: f32 = 16.0;
pub(crate) const READER_PAD_PT: (f32, f32) = (14.0, 16.0);
pub(crate) const READER_GAP_PT: f32 = 12.0;
pub(crate) const READER_INSET_PT: f32 = 12.0;
/// The author's picture in the preview.
pub(crate) const READER_AUTHOR_PT: f32 = 32.0;
/// Its motion (§3.3): it grows from this scale with a fade of this long, and leaves in the other.
pub(crate) const READER_ENTER_SCALE: f32 = 0.96;
pub(crate) const READER_ENTER_S: f32 = 0.12;
pub(crate) const READER_LEAVE_S: f32 = 0.14;
/// The preview's text (§3.2): one step larger than body (15 at the default 14), line height 1.5.
pub(crate) const TYPE_READER: Font = {
    let size = TYPE_BODY_PT * 15.0 / 14.0;
    Font(TextStyle::new(size, WEIGHT_REGULAR).lh(size * 1.5))
};

/// A state's colours (§4.4): its ink (the pill's icon and word), the pill's fill, and the
/// card's rule.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct StateColours {
    pub(crate) ink: Color,
    pub(crate) fill: Color,
    pub(crate) rule: Color,
}

/// `state`'s colours in `palette` (§4.4): from `success` for Open, the merged violet,
/// `danger` for Closed, `text.muted` for Draft. The rule is that colour held to the rule's
/// floor; the pill's fill is the message list tinted with it; its icon and word are that
/// colour held to 4.5:1 on the fill.
pub(crate) fn state_colours(state: CardState, palette: &Palette) -> StateColours {
    let base = match state {
        CardState::Open => palette.success,
        CardState::Merged => palette.merged,
        CardState::Closed => palette.danger,
        _ => palette.text_muted,
    };
    let fill = mix_oklab(palette.surface_content, base, STATE_PILL_FILL_SHARE);
    StateColours {
        ink: pill_ink(base, fill, palette),
        fill,
        rule: card_rule(base, palette),
    }
}
