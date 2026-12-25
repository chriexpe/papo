//! Fitting a colour to the contrast its text needs. The design's values are targets: with any
//! accent and background colour, one that would break a floor gives way as little as it must.
//!
//! - A background that carries a meaning, and a colour drawn on surfaces, keep their hue and
//!   chroma and move their lightness.
//! - A tinted neutral surface keeps its lightness, so that the steps between surfaces stay as
//!   designed, and loses tint.

use super::colour::{Colour, Lch};
use super::theme::Theme;

/// How far the lightness moves per step while it looks for a floor.
const LIGHTNESS_STEP: f32 = 0.002;
/// How much chroma a tinted surface gives up per step.
const CHROMA_STEP: f32 = 0.001;
/// The contrast of text that is read: WCAG AA.
pub(super) const TEXT_FLOOR: f32 = 4.5;
/// The contrast of a mark without words: WCAG's for graphics.
pub(super) const MARK_FLOOR: f32 = 3.0;

/// The text that has to stay readable on a surface.
pub(super) struct Text {
    pub(super) primary: Colour,
    pub(super) secondary: Colour,
    pub(super) muted: Colour,
}

impl Text {
    /// Primary text at 13:1, secondary at 7:1 and muted at 4.5:1.
    pub(super) fn reads_on(&self, background: Colour) -> bool {
        self.primary.contrast(background) >= 13.0
            && self.secondary.contrast(background) >= 7.0
            && self.muted.contrast(background) >= TEXT_FLOOR
    }
}

/// `surface` with as much of its tint as keeps it `readable`; at none it is the designed grey.
pub(super) fn tinted_surface(surface: Lch, readable: impl Fn(Colour) -> bool) -> Colour {
    let mut candidate = surface;
    loop {
        let colour = candidate.colour();
        if candidate.chroma <= 0.0 || readable(colour) {
            return colour;
        }
        candidate.chroma = (candidate.chroma - CHROMA_STEP).max(0.0);
    }
}

/// `background` moved away from the text until `text` reads on it.
pub(super) fn readable_background(background: Colour, theme: Theme, text: &Text) -> Colour {
    reach_floor(background.lch(), away_from_text(theme), |candidate| {
        text.reads_on(candidate)
    })
}

/// The background of a row that concerns the reader, at `hue_degrees`.
pub(super) fn highlight(theme: Theme, hue_degrees: f32, text: &Text, link: Colour) -> Colour {
    let (lightness, chroma) = theme.highlight_start();
    let start = Lch::new(lightness, chroma, hue_degrees.rem_euclid(360.0));
    reach_floor(start, away_from_text(theme), |candidate| {
        text.reads_on(candidate) && link.contrast(candidate) >= TEXT_FLOOR
    })
}

/// `ink` moved away from `surfaces` until it keeps `floor` on every one of them.
pub(super) fn readable_ink(ink: Lch, theme: Theme, surfaces: &[Colour], floor: f32) -> Colour {
    reach_floor(ink, -away_from_text(theme), |candidate| {
        surfaces
            .iter()
            .all(|surface| candidate.contrast(*surface) >= floor)
    })
}

/// `fill` darkened until white text reads on it.
pub(super) fn fill_under_white(fill: Lch) -> Colour {
    reach_floor(fill, -LIGHTNESS_STEP, |candidate| {
        candidate.contrast(Colour::WHITE) >= TEXT_FLOOR
    })
}

/// The step that takes a surface's lightness away from its text: darker under light text.
fn away_from_text(theme: Theme) -> f32 {
    if theme.is_dark() {
        -LIGHTNESS_STEP
    } else {
        LIGHTNESS_STEP
    }
}

/// The first `readable` colour from `start` on in `step`s of lightness, each with as much of the
/// chroma as sRGB shows; the last one between black and white when none is.
fn reach_floor(start: Lch, step: f32, readable: impl Fn(Colour) -> bool) -> Colour {
    let mut candidate = start;
    loop {
        let colour = candidate.fitted();
        let next = candidate.lightness + step;
        if readable(colour) || !(0.0..=1.0).contains(&next) {
            return colour;
        }
        candidate.lightness = next;
    }
}
