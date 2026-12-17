//! Dimensions and typography for link cards and Quick Preview.

use rune::TextStyle;

use super::{Font, TYPE_BODY_PT, WEIGHT_REGULAR};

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
