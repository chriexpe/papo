//! Ready-made background colours, and the arrangements that add further colours to a first one.

use super::background::{Background, BackgroundColour};

/// A ready-made background; the client gives it its name.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[expect(missing_docs, reason = "each is named after its look")]
pub enum BackgroundPreset {
    Neutral,
    Ink,
    Slate,
    Moss,
    Teal,
    Plum,
    Rose,
    Ember,
    Sand,
    Dusk,
    Lagoon,
    Aurora,
    Sunset,
    Forest,
    MonoBlue,
    MonoGreen,
}

impl BackgroundPreset {
    /// Every preset, in the settings' order.
    pub const ALL: [Self; 16] = [
        Self::Neutral,
        Self::Ink,
        Self::Slate,
        Self::Moss,
        Self::Teal,
        Self::Plum,
        Self::Rose,
        Self::Ember,
        Self::Sand,
        Self::Dusk,
        Self::Lagoon,
        Self::Aurora,
        Self::Sunset,
        Self::Forest,
        Self::MonoBlue,
        Self::MonoGreen,
    ];

    /// Its colours and strength.
    #[must_use]
    pub fn background(self) -> Background {
        let (colours, strength): (&[(f32, f32)], f32) = match self {
            Self::Neutral => (&[], 0.0),
            Self::Ink => (&[(255.0, 0.45)], 0.40),
            Self::Slate => (&[(235.0, 0.25)], 0.55),
            Self::Moss => (&[(135.0, 0.55)], 0.45),
            Self::Teal => (&[(190.0, 0.55)], 0.45),
            Self::Plum => (&[(320.0, 0.55)], 0.45),
            Self::Rose => (&[(10.0, 0.50)], 0.40),
            Self::Ember => (&[(45.0, 0.60)], 0.40),
            Self::Sand => (&[(80.0, 0.40)], 0.45),
            Self::Dusk => (&[(290.0, 0.55), (20.0, 0.55)], 0.50),
            Self::Lagoon => (&[(200.0, 0.60), (150.0, 0.55)], 0.50),
            Self::Aurora => (&[(150.0, 0.60), (270.0, 0.60), (200.0, 0.50)], 0.55),
            Self::Sunset => (&[(30.0, 0.65), (350.0, 0.60)], 0.50),
            Self::Forest => (&[(140.0, 0.50), (100.0, 0.40)], 0.50),
            Self::MonoBlue => (&[(250.0, 0.85)], 0.70),
            Self::MonoGreen => (&[(135.0, 0.85)], 0.70),
        };
        let colours: Vec<BackgroundColour> = colours
            .iter()
            .map(|&(hue_degrees, vividness)| BackgroundColour {
                hue_degrees,
                vividness,
            })
            .collect();
        Background::new(&colours, strength)
    }

    /// The preset that `background` is, to the settings' resolution.
    #[must_use]
    pub fn matching(background: &Background) -> Option<Self> {
        Self::ALL
            .into_iter()
            .find(|preset| preset.background().is_shown_as(background))
    }
}

impl Background {
    /// Whether the settings would show both alike.
    fn is_shown_as(&self, other: &Self) -> bool {
        let (mine, others) = (self.colours(), other.colours());
        if mine.is_empty() && others.is_empty() {
            return true;
        }
        mine.len() == others.len()
            && (self.strength() - other.strength()).abs() < 0.005
            && mine.iter().zip(others).all(|(one, two)| {
                hue_distance(one.hue_degrees, two.hue_degrees) < 0.5
                    && (one.vividness - two.vividness).abs() < 0.005
            })
    }

    /// The first colour with others placed around it at its vividness: its opposite, two evenly
    /// spaced, two neighbours, or two beside the opposite. `step` goes through them in turn.
    #[must_use]
    pub fn in_harmony(&self, step: usize) -> Self {
        const HUE_OFFSETS_DEGREES: [&[f32]; 4] =
            [&[180.0], &[120.0, 240.0], &[30.0, -30.0], &[150.0, 210.0]];
        let Some(first) = self.colours().first().copied() else {
            return self.clone();
        };
        let offsets = HUE_OFFSETS_DEGREES[step % HUE_OFFSETS_DEGREES.len()];
        let others = offsets.iter().map(|offset| BackgroundColour {
            hue_degrees: first.hue_degrees + offset,
            ..first
        });
        let colours: Vec<BackgroundColour> = std::iter::once(first).chain(others).collect();
        Self::new(&colours, self.strength())
    }
}

/// How far apart two hues are around the circle, 0–180 degrees.
fn hue_distance(one: f32, two: f32) -> f32 {
    let apart = (one - two).rem_euclid(360.0);
    apart.min(360.0 - apart)
}
