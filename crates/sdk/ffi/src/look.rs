//! Papo's look for a phone: what a person chose about the colours, and the colours that follow.
//! The rules are the shared UI's; storing the choice, following the system and drawing are native.

use papo_sdk_ui as ui;

use crate::people_records::FfiRgb;

/// Declares a foreign enumeration of a shared one, value by value in both directions.
macro_rules! foreign_choice {
    ($(#[$about:meta])* $foreign:ident of $shared:ident { $($(#[$value_about:meta])* $value:ident),+ $(,)? }) => {
        $(#[$about])*
        #[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
        pub enum $foreign {
            $($(#[$value_about])* $value),+
        }
        impl From<ui::$shared> for $foreign {
            fn from(value: ui::$shared) -> Self {
                match value {
                    $(ui::$shared::$value => Self::$value),+
                }
            }
        }
        impl From<$foreign> for ui::$shared {
            fn from(value: $foreign) -> Self {
                match value {
                    $($foreign::$value => Self::$value),+
                }
            }
        }
    };
}

foreign_choice! {
    /// A colour theme.
    FfiTheme of Theme {
        /// True black on every large surface.
        Oled,
        /// Dark grey.
        Graphite,
        /// White surfaces.
        Light,
        /// Every surface a step below white.
        SoftLight,
    }
}

foreign_choice! {
    /// The colour of links, buttons and what is chosen.
    FfiAccent of Accent {
        /// Papo's own.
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
}

foreign_choice! {
    /// A ready-made background, which native code gives its name.
    FfiBackgroundPreset of BackgroundPreset {
        /// No colour at all.
        Neutral,
        /// Papo's own: a quiet blue.
        Ink,
        /// A greyer blue.
        Slate,
        /// Green.
        Moss,
        /// Between blue and green.
        Teal,
        /// Violet.
        Plum,
        /// Red.
        Rose,
        /// Orange.
        Ember,
        /// Yellow.
        Sand,
        /// Violet to red.
        Dusk,
        /// Teal to green.
        Lagoon,
        /// Green, blue and teal.
        Aurora,
        /// Orange to pink.
        Sunset,
        /// Two greens.
        Forest,
        /// A strong blue.
        MonoBlue,
        /// A strong green.
        MonoGreen,
    }
}

/// One background colour.
#[derive(Clone, Copy, Debug, PartialEq, uniffi::Record)]
pub struct FfiBackgroundColour {
    /// Its `OKLCH` hue in degrees.
    pub hue_degrees: f32,
    /// How much colour it has, 0–1.
    pub vividness: f32,
}
impl From<ui::BackgroundColour> for FfiBackgroundColour {
    fn from(value: ui::BackgroundColour) -> Self {
        Self {
            hue_degrees: value.hue_degrees,
            vividness: value.vividness,
        }
    }
}
impl From<FfiBackgroundColour> for ui::BackgroundColour {
    fn from(value: FfiBackgroundColour) -> Self {
        Self {
            hue_degrees: value.hue_degrees,
            vividness: value.vividness,
        }
    }
}

/// The background colours: the first tints every surface, up to two more make a gradient.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct FfiBackground {
    /// First to last; colours past the third are ignored.
    pub colours: Vec<FfiBackgroundColour>,
    /// How much of them reaches the surfaces, 0–1.
    pub strength: f32,
}
impl From<ui::Background> for FfiBackground {
    fn from(value: ui::Background) -> Self {
        Self {
            colours: value.colours().iter().copied().map(Into::into).collect(),
            strength: value.strength(),
        }
    }
}
impl From<FfiBackground> for ui::Background {
    fn from(value: FfiBackground) -> Self {
        let colours: Vec<ui::BackgroundColour> =
            value.colours.into_iter().map(Into::into).collect();
        Self::new(&colours, value.strength)
    }
}

/// The hues behind messages that concern the reader, in `OKLCH` degrees.
#[derive(Clone, Copy, Debug, PartialEq, uniffi::Record)]
pub struct FfiHighlightHues {
    /// A message that names the reader, or a reply that pings them.
    pub mention_degrees: f32,
    /// A message to everyone.
    pub everyone_degrees: f32,
    /// A reply to the reader that does not ping them.
    pub reply_degrees: f32,
}
impl From<ui::HighlightHues> for FfiHighlightHues {
    fn from(value: ui::HighlightHues) -> Self {
        Self {
            mention_degrees: value.mention_degrees,
            everyone_degrees: value.everyone_degrees,
            reply_degrees: value.reply_degrees,
        }
    }
}
impl From<FfiHighlightHues> for ui::HighlightHues {
    fn from(value: FfiHighlightHues) -> Self {
        Self {
            mention_degrees: value.mention_degrees,
            everyone_degrees: value.everyone_degrees,
            reply_degrees: value.reply_degrees,
        }
    }
}

/// Everything a person chose about the colours.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct FfiLookChoice {
    /// The theme drawn now.
    pub theme: FfiTheme,
    /// Links, buttons and what is chosen.
    pub accent: FfiAccent,
    /// The tint of the surfaces.
    pub background: FfiBackground,
    /// The rows that concern the reader.
    pub highlight_hues: FfiHighlightHues,
}
impl From<FfiLookChoice> for ui::LookChoice {
    fn from(value: FfiLookChoice) -> Self {
        Self {
            theme: value.theme.into(),
            accent: value.accent.into(),
            background: value.background.into(),
            highlight_hues: value.highlight_hues.into(),
        }
    }
}

/// A phone's colours, each fitted so that text stays readable.
#[derive(Clone, uniffi::Record)]
pub struct FfiPhonePalette {
    /// The screens that list conversations and settings: one colour, or the two or three of a
    /// gradient from top to bottom.
    pub sidebar: Vec<FfiRgb>,
    /// The conversation.
    pub content: FfiRgb,
    /// A row or card on `sidebar`.
    pub row: FfiRgb,
    /// A block within a message, a row or a panel.
    pub tile: FfiRgb,
    /// A chosen or unread row.
    pub selected: FfiRgb,
    /// Behind a message that names the reader.
    pub highlight_mention: FfiRgb,
    /// Behind a message to everyone.
    pub highlight_everyone: FfiRgb,
    /// Behind a reply to the reader that does not ping them.
    pub highlight_reply: FfiRgb,
    /// Timestamps, labels and what is beside the point.
    pub muted: FfiRgb,
    /// Links and the interface's tint.
    pub link: FfiRgb,
    /// Text on a button filled with `link`.
    pub on_link: FfiRgb,
    /// The accent under white text.
    pub accent_fill: FfiRgb,
    /// One line about what went wrong.
    pub danger_text: FfiRgb,
    /// One line about what to be careful with.
    pub warning_text: FfiRgb,
    /// One line about what is as it should be.
    pub success_text: FfiRgb,
    /// The presence Available.
    pub available: FfiRgb,
    /// The presence Away.
    pub away: FfiRgb,
    /// The presence Busy.
    pub busy: FfiRgb,
}
impl From<&ui::PhonePalette> for FfiPhonePalette {
    fn from(value: &ui::PhonePalette) -> Self {
        Self {
            sidebar: value.sidebar.iter().copied().map(Into::into).collect(),
            content: value.content.into(),
            row: value.row.into(),
            tile: value.tile.into(),
            selected: value.selected.into(),
            highlight_mention: value.highlight_mention.into(),
            highlight_everyone: value.highlight_everyone.into(),
            highlight_reply: value.highlight_reply.into(),
            muted: value.muted.into(),
            link: value.link.into(),
            on_link: value.on_link.into(),
            accent_fill: value.accent_fill.into(),
            danger_text: value.danger_text.into(),
            warning_text: value.warning_text.into(),
            success_text: value.success_text.into(),
            available: value.available.into(),
            away: value.away.into(),
            busy: value.busy.into(),
        }
    }
}

/// The colours of one choice, and the rules that fit another colour to them. Immutable.
#[derive(uniffi::Object)]
pub struct FfiPhoneLook {
    inner: ui::PhoneLook,
}

#[uniffi::export]
impl FfiPhoneLook {
    /// Fits every colour of `choice`. Values outside their ranges are held to them.
    #[uniffi::constructor]
    #[must_use]
    pub fn new(choice: FfiLookChoice) -> Self {
        Self {
            inner: ui::PhoneLook::new(&choice.into()),
        }
    }

    /// The fitted colours.
    #[must_use]
    pub fn palette(&self) -> FfiPhonePalette {
        self.inner.palette().into()
    }

    /// A name in its role's colour, moved in lightness until it reads wherever a name stands.
    #[must_use]
    pub fn name(&self, role: FfiRgb) -> FfiRgb {
        self.inner.name(role.into()).into()
    }

    /// A card's line, or another mark without words, in a colour that somebody gave it.
    #[must_use]
    pub fn mark(&self, chosen: FfiRgb) -> FfiRgb {
        self.inner.mark(chosen.into()).into()
    }
}

/// The background until one is chosen.
#[uniffi::export]
#[must_use]
pub fn default_background() -> FfiBackground {
    ui::Background::default().into()
}

/// The highlights' hues until others are chosen.
#[uniffi::export]
#[must_use]
pub fn default_highlight_hues() -> FfiHighlightHues {
    ui::HighlightHues::default().into()
}

/// The ready-made backgrounds, in the settings' order.
#[uniffi::export]
#[must_use]
pub fn background_presets() -> Vec<FfiBackgroundPreset> {
    ui::BackgroundPreset::ALL.map(Into::into).to_vec()
}

/// The colours and strength of `preset`.
#[uniffi::export]
#[must_use]
pub fn preset_background(preset: FfiBackgroundPreset) -> FfiBackground {
    ui::BackgroundPreset::from(preset).background().into()
}

/// The preset that `background` is, if it is one.
#[uniffi::export]
#[must_use]
pub fn matching_preset(background: FfiBackground) -> Option<FfiBackgroundPreset> {
    ui::BackgroundPreset::matching(&background.into()).map(Into::into)
}

/// `background` with its first colour kept and others arranged around it; `step` goes through the
/// arrangements in turn.
#[uniffi::export]
#[must_use]
pub fn background_in_harmony(background: FfiBackground, step: u32) -> FfiBackground {
    let step = usize::try_from(step).unwrap_or(0);
    ui::Background::from(background).in_harmony(step).into()
}

/// How an accent is shown where it is chosen on `theme`.
#[uniffi::export]
#[must_use]
pub fn accent_swatch(accent: FfiAccent, theme: FfiTheme) -> FfiRgb {
    ui::accent_swatch(accent.into(), theme.into()).into()
}

/// How a highlight's hue is shown where it is chosen on `theme`.
#[uniffi::export]
#[must_use]
pub fn hue_swatch(hue_degrees: f32, theme: FfiTheme) -> FfiRgb {
    ui::hue_swatch(hue_degrees, theme.into()).into()
}

/// How a background colour is shown where it is chosen.
#[uniffi::export]
#[must_use]
pub fn background_swatch(colour: FfiBackgroundColour) -> FfiRgb {
    ui::background_swatch(colour.into()).into()
}
