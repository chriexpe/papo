//! Papo's four themes and the `OKLCH` lightness each gives the neutral colours, before a
//! background colour tints them.

/// A colour theme. Which one follows the system is the client's to decide.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Theme {
    /// True black on every large surface.
    Oled,
    /// Dark grey.
    Graphite,
    /// White surfaces.
    Light,
    /// Every surface a step below white, so white rows stand out.
    SoftLight,
}

/// `OKLCH` lightness (0–1) of a theme's neutral colours.
pub(super) struct Lightness {
    pub(super) sidebar: f32,
    pub(super) content: f32,
    pub(super) pill: f32,
    pub(super) hover: f32,
    pub(super) code: f32,
    pub(super) text_primary: f32,
    pub(super) text_secondary: f32,
    pub(super) text_muted: f32,
    /// A block on a phone's screens. The desktop's settings tile has no counterpart to it: it is
    /// the pill on dark themes, which a phone's block would vanish on.
    pub(super) phone_tile: f32,
    /// Muted text on a phone, which sits on `phone_tile` too.
    pub(super) phone_text_muted: f32,
}

impl Theme {
    /// Every theme, in the settings' order.
    pub const ALL: [Self; 4] = [Self::Oled, Self::Graphite, Self::Light, Self::SoftLight];

    /// Whether its text is lighter than its surfaces.
    #[must_use]
    pub fn is_dark(self) -> bool {
        matches!(self, Self::Oled | Self::Graphite)
    }

    /// Where a highlighted row's background starts: its lightness and fixed chroma.
    pub(super) fn highlight_start(self) -> (f32, f32) {
        match self {
            Self::Oled => (0.170, 0.040),
            Self::Graphite => (0.262, 0.030),
            Self::Light => (0.962, 0.035),
            Self::SoftLight => (0.942, 0.040),
        }
    }

    pub(super) fn lightness(self) -> Lightness {
        match self {
            Self::Oled => Lightness {
                sidebar: 0.000,
                content: 0.000,
                pill: 0.175,
                hover: 0.195,
                code: 0.135,
                text_primary: 0.965,
                text_secondary: 0.800,
                text_muted: 0.645,
                phone_tile: 0.212,
                phone_text_muted: 0.660,
            },
            Self::Graphite => Lightness {
                sidebar: 0.228,
                content: 0.252,
                pill: 0.270,
                hover: 0.275,
                code: 0.222,
                text_primary: 0.955,
                text_secondary: 0.800,
                text_muted: 0.665,
                phone_tile: 0.303,
                phone_text_muted: 0.712,
            },
            Self::Light => Lightness {
                sidebar: 0.972,
                content: 1.000,
                pill: 1.000,
                hover: 0.940,
                code: 0.968,
                text_primary: 0.215,
                text_secondary: 0.400,
                text_muted: 0.520,
                phone_tile: 0.944,
                phone_text_muted: 0.495,
            },
            Self::SoftLight => Lightness {
                sidebar: 0.950,
                content: 0.975,
                pill: 1.000,
                hover: 0.918,
                code: 0.945,
                text_primary: 0.215,
                text_secondary: 0.395,
                text_muted: 0.505,
                phone_tile: 0.922,
                phone_text_muted: 0.480,
            },
        }
    }
}
