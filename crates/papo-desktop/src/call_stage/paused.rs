//! What a picture that doesn't move says over itself (`docs/design.md` §17.2): "Video paused: weak
//! connection" while the server paused it for yours, or that the call is reconnecting. At the
//! centre, on the stage's tiles, in the call viewer and on the floating video alike. Whoever draws
//! the picture dims its last frame.
//!
//! Which videos are paused is `call::paused`'s.

use papo_sdk::VideoKind;
use rune::El;

use super::name_chip::{CENTRE_CHIP_EDGE_PT, centre_chip};
use super::tiles::centred;
use crate::call::pill::Problem;
use crate::call::shown::{Person, Stage};
use crate::design::{Look, TileInk};
use crate::icons::WARNING;
use crate::strings;

/// What `person`'s `kind` says while it is paused; none while it isn't.
pub(crate) fn paused_words(
    stage: &Stage,
    person: &Person,
    kind: VideoKind,
) -> Option<&'static str> {
    person
        .video_paused(kind)
        .then(|| still_words(stage, strings::call_camera_paused()))
}

/// Why a picture doesn't move: the call is reconnecting, which stops them all, else `why`.
pub(super) fn still_words(stage: &Stage, why: &'static str) -> &'static str {
    match stage {
        Stage::Inside {
            problem: Some(Problem::Reconnecting),
            ..
        } => strings::call_reconnecting(),
        _ => why,
    }
}

/// `words` over a picture that doesn't move, at the centre of what holds it, of `size` points.
pub(crate) fn still_notice(words: &str, size: [f32; 2], look: &Look) -> El {
    let ink = TileInk::of(look);
    centred(centre_chip(
        Some((&WARNING, ink.chip_warning)),
        words,
        ink.chip_warning,
        size,
        look,
    ))
    .px(CENTRE_CHIP_EDGE_PT)
}

#[cfg(test)]
mod tests {
    use rune::{Env, Runtime, el};

    use super::still_notice;
    use crate::design::{Look, Theme};

    const WORDS: [&str; 4] = [
        "Video paused: weak connection",
        "Vídeo pausado: conexão fraca",
        "Weak connection",
        "Reconnecting…",
    ];

    /// How `words` are drawn on a tile of `size` points: as words, or as the mark that says them.
    fn drawn_as_words(words: &'static str, size: [f32; 2]) -> bool {
        let mut rt = Runtime::with_text(
            (words, size),
            |&(words, size), _| {
                let notice = still_notice(words, size, &Look::new(Theme::Graphite));
                el().size(size[0], size[1]).child(notice)
            },
            (size[0], size[1]),
            Env::default(),
            crate::fonts::text_system(),
        );
        rt.frame(0.0);
        let elements = rt.elements();
        for element in &elements {
            let [x, y, width, height] = element.rect;
            assert!(
                x >= 0.0 && y >= 0.0 && x + width <= size[0] && y + height <= size[1],
                "{words} past the edges of {size:?}: {:?}",
                element.rect
            );
            assert!(!element.text_cut, "{words} on {size:?}");
        }
        let says = |said: &Option<String>| said.as_deref() == Some(words);
        let as_words = elements.iter().any(|element| says(&element.text));
        assert!(
            as_words || elements.iter().any(|element| says(&element.label)),
            "{words} on {size:?}"
        );
        as_words
    }

    #[test]
    fn no_tile_cuts_what_its_picture_says() {
        for words in WORDS {
            // From an upright picture of the smallest tile to a wide one, short and tall.
            for width in (40_u16..=260).step_by(4).map(f32::from) {
                for height in [72.0, 200.0] {
                    let as_words = drawn_as_words(words, [width, height]);
                    assert!(as_words || width < 128.0, "{words} on {width}×{height}");
                }
            }
            assert!(!drawn_as_words(words, [40.0, 72.0]), "{words}");
        }
    }
}
