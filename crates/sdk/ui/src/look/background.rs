//! The colours a person chooses: the accent, up to three background colours with their strength,
//! and the highlights' hues; and how much of a background colour reaches a neutral one.

use super::colour::Lch;

/// The accents, one hue each.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum Accent {
    /// Papo's own.
    #[default]
    Blue,
    /// Between blue and violet.
    Indigo,
    /// Between blue and green.
    Teal,
    /// Green.
    Green,
    /// Pink.
    Pink,
    /// Orange.
    Orange,
}

impl Accent {
    /// Every accent, in the settings' order.
    pub const ALL: [Self; 6] = [
        Self::Blue,
        Self::Indigo,
        Self::Teal,
        Self::Green,
        Self::Pink,
        Self::Orange,
    ];

    /// Its `OKLCH` hue in degrees.
    pub(super) fn hue_degrees(self) -> f32 {
        match self {
            Self::Blue => 256.0,
            Self::Indigo => 278.0,
            Self::Teal => 196.0,
            Self::Green => 152.0,
            Self::Pink => 352.0,
            Self::Orange => 52.0,
        }
    }
}

/// One background colour, a point on the settings' colour field.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BackgroundColour {
    /// Its `OKLCH` hue in degrees.
    pub hue_degrees: f32,
    /// How much colour it has, 0–1.
    pub vividness: f32,
}

/// The most background colours: the first tints every surface, the others make the gradient of
/// the screens that list conversations.
pub const MAX_BACKGROUND_COLOURS: usize = 3;

/// The background colours and how much of them reaches the surfaces.
#[derive(Clone, Debug, PartialEq)]
pub struct Background {
    colours: Vec<BackgroundColour>,
    strength: f32,
}

impl Default for Background {
    fn default() -> Self {
        let blue = BackgroundColour {
            hue_degrees: 255.0,
            vividness: 0.45,
        };
        Self::new(&[blue], 0.40)
    }
}

/// The tint's chroma at full strength and vividness, before the mid-tone weighting.
const TINT_CHROMA: f32 = 0.075;
/// How close to black or white, in `OKLCH` lightness, the tint fades out, so that pure black and
/// pure white stay untinted.
const TINT_EDGE: f32 = 0.03;

impl Background {
    /// The first [`MAX_BACKGROUND_COLOURS`] of `colours` at `strength`, each value held to its
    /// range; one that is no number counts as 0.
    #[must_use]
    pub fn new(colours: &[BackgroundColour], strength: f32) -> Self {
        let finite = |value: f32| if value.is_finite() { value } else { 0.0 };
        let colours = colours
            .iter()
            .take(MAX_BACKGROUND_COLOURS)
            .map(|colour| BackgroundColour {
                hue_degrees: finite(colour.hue_degrees).rem_euclid(360.0),
                vividness: finite(colour.vividness).clamp(0.0, 1.0),
            })
            .collect();
        Self {
            colours,
            strength: finite(strength).clamp(0.0, 1.0),
        }
    }

    /// The colours, first to last.
    #[must_use]
    pub fn colours(&self) -> &[BackgroundColour] {
        &self.colours
    }

    /// How much of the colours reaches the surfaces, 0–1.
    #[must_use]
    pub fn strength(&self) -> f32 {
        self.strength
    }

    /// A neutral colour at `lightness` with `colour`'s tint: chroma `strength × vividness × 0.075
    /// × (0.3 + 0.7 × (1 − |2L − 1|))`, strongest in the mid-tones and fading to none at black
    /// and white.
    pub(super) fn tinted(&self, colour: Option<BackgroundColour>, lightness: f32) -> Lch {
        let Some(colour) = colour else {
            return Lch::new(lightness, 0.0, 0.0);
        };
        let midtone = 0.3 + 0.7 * (1.0 - (2.0 * lightness - 1.0).abs());
        let edge = (lightness.min(1.0 - lightness) / TINT_EDGE).clamp(0.0, 1.0);
        let chroma = self.strength * colour.vividness * TINT_CHROMA * midtone * edge;
        Lch::new(lightness, chroma, colour.hue_degrees)
    }

    /// A text colour at `lightness`: half the first colour's tint.
    pub(super) fn text(&self, lightness: f32) -> Lch {
        let tinted = self.tinted(self.first(), lightness);
        Lch {
            chroma: tinted.chroma * 0.5,
            ..tinted
        }
    }

    /// The colour that tints every surface.
    pub(super) fn first(&self) -> Option<BackgroundColour> {
        self.colours.first().copied()
    }
}

/// The hues of the backgrounds behind messages that concern the reader, in `OKLCH` degrees.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HighlightHues {
    /// A message that names the reader, or a reply that pings them.
    pub mention_degrees: f32,
    /// A message to everyone.
    pub everyone_degrees: f32,
    /// A reply to the reader that does not ping them.
    pub reply_degrees: f32,
}

impl Default for HighlightHues {
    /// Amber, violet and teal.
    fn default() -> Self {
        Self {
            mention_degrees: 75.0,
            everyone_degrees: 293.5,
            reply_degrees: 196.0,
        }
    }
}
