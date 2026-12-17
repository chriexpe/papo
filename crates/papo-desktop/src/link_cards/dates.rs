//! A card's dates, written as the timeline writes its own (`papo-link-cards-design.md` §3.2,
//! §4): when a post was published as its local time and the day a date separator would name
//! or the publication day alone. Invalid timestamps are omitted.

use crate::message_media::received::MediaStyle;
use crate::strings;
use crate::timeline::local_time::day_label;

/// `instant` (RFC 3339) in Unix microseconds.
fn instant_us(instant: &str) -> Option<i64> {
    chrono::DateTime::parse_from_rfc3339(instant)
        .ok()
        .map(|time| time.timestamp_micros())
}

/// Whether `instant` is a time a card can show (RFC 3339).
pub(crate) fn reads(instant: &str) -> bool {
    instant_us(instant).is_some()
}

/// When something was published: "14:01 · Today", "09:30 · Monday, 14 December".
pub(crate) fn published(instant: &str, style: &MediaStyle) -> Option<String> {
    let at_us = instant_us(instant)?;
    let time = style.local_time.time_label(at_us);
    let day = day_label(style.local_time.day_of(at_us), style.today);
    Some(strings::card_joined(&time, &day))
}

/// The day something was published, as a date separator names it: "Today", "Monday, 14
/// December".
pub(crate) fn day(instant: &str, style: &MediaStyle) -> Option<String> {
    let at_us = instant_us(instant)?;
    Some(day_label(style.local_time.day_of(at_us), style.today))
}
