//! What a phone's screens are drawn with: every colour that follows the theme, the accent, the
//! background colours or the highlights' hues, fitted to its contrast floors.
//!
//! Surfaces, highlights, links and feedback are the desktop's (`design::Palette` in
//! `crates/papo-desktop`), so the same choice looks the same on both; the block colour and the
//! muted text are a phone's own (`theme`).

use super::background::{Accent, Background, BackgroundColour, HighlightHues};
use super::colour::{Colour, Lch};
use super::floors::{self, MARK_FLOOR, TEXT_FLOOR, Text};
use super::theme::Theme;

/// A colour as 8-bit sRGB channels: red, green, blue.
pub type Rgb = [u8; 3];

const ACCENT_CHROMA: f32 = 0.18;
const LINK_CHROMA: f32 = 0.15;
const HUE_SWATCH_CHROMA: f32 = 0.15;
/// A mention's red, a presence of Busy, and the danger text's hue.
const RED_HUE_DEGREES: f32 = 25.0;
const GREEN_HUE_DEGREES: f32 = 150.0;
/// The contrast of primary text on a phone's block: WCAG AAA. The surfaces' own 13:1 would leave no
/// lightness for a block that shows on them.
const TILE_PRIMARY_FLOOR: f32 = 7.0;
/// `OLED`'s sidebar is black, where a mix with the accent would not show, so its selected row
/// starts from this lightness.
const OLED_SELECTED_BASE_LIGHTNESS: f32 = 0.139;

/// Everything a person chose about the colours.
#[derive(Clone, Debug, PartialEq)]
pub struct LookChoice {
    /// The theme drawn now.
    pub theme: Theme,
    /// Links, buttons and what is chosen.
    pub accent: Accent,
    /// The tint of the surfaces.
    pub background: Background,
    /// The rows that concern the reader.
    pub highlight_hues: HighlightHues,
}

/// A phone's colours for one [`LookChoice`].
#[derive(Clone, Debug, PartialEq)]
pub struct PhonePalette {
    /// The screens that list conversations and settings: one colour, or the two or three of a
    /// gradient from top to bottom.
    pub sidebar: Vec<Rgb>,
    /// The conversation.
    pub content: Rgb,
    /// A row or card on `sidebar`.
    pub row: Rgb,
    /// A block within a message, a row or a panel: code, a field, a file.
    pub tile: Rgb,
    /// A chosen or unread row.
    pub selected: Rgb,
    /// Behind a message that names the reader.
    pub highlight_mention: Rgb,
    /// Behind a message to everyone.
    pub highlight_everyone: Rgb,
    /// Behind a reply to the reader that does not ping them.
    pub highlight_reply: Rgb,
    /// Timestamps, labels and what is beside the point.
    pub muted: Rgb,
    /// Links and the interface's tint.
    pub link: Rgb,
    /// Text on a button filled with `link`.
    pub on_link: Rgb,
    /// The accent under white text.
    pub accent_fill: Rgb,
    /// One line about what went wrong.
    pub danger_text: Rgb,
    /// One line about what to be careful with.
    pub warning_text: Rgb,
    /// One line about what is as it should be.
    pub success_text: Rgb,
    /// The presence Available.
    pub available: Rgb,
    /// The presence Away.
    pub away: Rgb,
    /// The presence Busy.
    pub busy: Rgb,
}

/// The colours of one [`LookChoice`], and the rules that fit another colour to them.
#[derive(Clone, Debug)]
pub struct PhoneLook {
    theme: Theme,
    palette: PhonePalette,
    /// Every surface a name or a card's line is drawn on.
    under_names: Vec<Colour>,
}

impl PhoneLook {
    /// Fits every colour of `choice`.
    #[must_use]
    pub fn new(choice: &LookChoice) -> Self {
        let theme = choice.theme;
        let on_theme = |dark: f32, light: f32| if theme.is_dark() { dark } else { light };
        let surfaces = Surfaces::new(choice);
        let text = &surfaces.text;

        let accent = accent_colour(choice.accent, theme);
        let selected = selected_row(choice, surfaces.first_sidebar(), accent, text);
        let accent_soft = surfaces.content.mixed(accent, on_theme(0.20, 0.12));
        let link = floors::readable_ink(
            Lch::new(
                on_theme(0.76, 0.50),
                LINK_CHROMA,
                choice.accent.hue_degrees(),
            ),
            theme,
            &[
                surfaces.content,
                surfaces.pill,
                surfaces.hover,
                surfaces.first_sidebar(),
                surfaces.code,
                surfaces.tile,
                selected,
                accent_soft,
            ],
            TEXT_FLOOR,
        );
        let highlight = |degrees: f32| floors::highlight(theme, degrees, text, link);
        let hues = choice.highlight_hues;
        let highlights = [
            highlight(hues.mention_degrees),
            highlight(hues.everyone_degrees),
            highlight(hues.reply_degrees),
        ];
        let feedback = |lightness: f32, chroma: f32, hue: f32| {
            Lch::new(lightness, chroma, hue).colour().to_rgb()
        };

        let palette = PhonePalette {
            sidebar: surfaces.sidebar.iter().map(|stop| stop.to_rgb()).collect(),
            content: surfaces.content.to_rgb(),
            row: surfaces.pill.to_rgb(),
            tile: surfaces.tile.to_rgb(),
            selected: selected.to_rgb(),
            highlight_mention: highlights[0].to_rgb(),
            highlight_everyone: highlights[1].to_rgb(),
            highlight_reply: highlights[2].to_rgb(),
            muted: surfaces.phone_muted.to_rgb(),
            link: link.to_rgb(),
            on_link: link.text_on().to_rgb(),
            accent_fill: floors::fill_under_white(Lch::new(
                0.555,
                ACCENT_CHROMA,
                choice.accent.hue_degrees(),
            ))
            .to_rgb(),
            danger_text: feedback(on_theme(0.74, 0.52), 0.11, RED_HUE_DEGREES),
            warning_text: feedback(on_theme(0.82, 0.50), 0.09, on_theme(80.0, 65.0)),
            success_text: feedback(on_theme(0.76, 0.50), 0.09, GREEN_HUE_DEGREES),
            available: Lch::new(on_theme(0.72, 0.57), 0.17, GREEN_HUE_DEGREES)
                .fitted()
                .to_rgb(),
            away: Lch::new(on_theme(0.78, 0.59), 0.15, 82.0).fitted().to_rgb(),
            busy: feedback(on_theme(0.66, 0.60), 0.20, RED_HUE_DEGREES),
        };
        let mut under_names = surfaces.sidebar;
        under_names.extend([surfaces.content, surfaces.pill, surfaces.tile, selected]);
        under_names.extend(highlights);
        Self {
            theme,
            palette,
            under_names,
        }
    }

    /// The fitted colours.
    #[must_use]
    pub fn palette(&self) -> &PhonePalette {
        &self.palette
    }

    /// A name in its role's colour `role`: its hue and chroma, its lightness moved until it reads
    /// on every surface a name sits on.
    #[must_use]
    pub fn name(&self, role: Rgb) -> Rgb {
        self.inked(role, TEXT_FLOOR)
    }

    /// A card's line, or another mark without words, in the colour `chosen` that somebody gave it.
    #[must_use]
    pub fn mark(&self, chosen: Rgb) -> Rgb {
        self.inked(chosen, MARK_FLOOR)
    }

    fn inked(&self, chosen: Rgb, floor: f32) -> Rgb {
        let ink = Colour::from_rgb(chosen).lch();
        floors::readable_ink(ink, self.theme, &self.under_names, floor).to_rgb()
    }
}

/// The surfaces and the text they were fitted to.
struct Surfaces {
    text: Text,
    phone_muted: Colour,
    sidebar: Vec<Colour>,
    content: Colour,
    pill: Colour,
    hover: Colour,
    code: Colour,
    tile: Colour,
}

impl Surfaces {
    fn new(choice: &LookChoice) -> Self {
        let lightness = choice.theme.lightness();
        let background = &choice.background;
        let first = background.first();
        let text = Text {
            primary: background.text(lightness.text_primary).colour(),
            secondary: background.text(lightness.text_secondary).colour(),
            muted: background.text(lightness.text_muted).colour(),
        };
        let phone_muted = background.text(lightness.phone_text_muted).colour();
        let surface = |colour: Option<BackgroundColour>, lightness: f32| {
            floors::tinted_surface(background.tinted(colour, lightness), |candidate| {
                text.reads_on(candidate)
            })
        };
        let sidebar = if background.colours().is_empty() {
            vec![surface(None, lightness.sidebar)]
        } else {
            let colours = background.colours().iter();
            colours
                .map(|colour| surface(Some(*colour), lightness.sidebar))
                .collect()
        };
        let tile = floors::tinted_surface(
            background.tinted(first, lightness.phone_tile),
            |candidate| {
                text.primary.contrast(candidate) >= TILE_PRIMARY_FLOOR
                    && phone_muted.contrast(candidate) >= TEXT_FLOOR
            },
        );
        Self {
            sidebar,
            content: surface(first, lightness.content),
            pill: surface(first, lightness.pill),
            hover: surface(first, lightness.hover),
            code: surface(first, lightness.code),
            tile,
            phone_muted,
            text,
        }
    }

    fn first_sidebar(&self) -> Colour {
        self.sidebar[0]
    }
}

/// The accent mixed into the sidebar, held to the text's floors.
fn selected_row(choice: &LookChoice, sidebar: Colour, accent: Colour, text: &Text) -> Colour {
    let base = match choice.theme {
        Theme::Oled => {
            let background = &choice.background;
            background
                .tinted(background.first(), OLED_SELECTED_BASE_LIGHTNESS)
                .colour()
        }
        Theme::Graphite | Theme::Light | Theme::SoftLight => sidebar,
    };
    let share = if choice.theme.is_dark() { 0.10 } else { 0.09 };
    floors::readable_background(base.mixed(accent, share), choice.theme, text)
}

fn accent_colour(accent: Accent, theme: Theme) -> Colour {
    let lightness = if theme.is_dark() { 0.70 } else { 0.555 };
    Lch::new(lightness, ACCENT_CHROMA, accent.hue_degrees()).colour()
}

/// How `accent` is shown where it is chosen on `theme`.
#[must_use]
pub fn accent_swatch(accent: Accent, theme: Theme) -> Rgb {
    accent_colour(accent, theme).to_rgb()
}

/// How a highlight's hue is shown where it is chosen on `theme`.
#[must_use]
pub fn hue_swatch(hue_degrees: f32, theme: Theme) -> Rgb {
    let lightness = if theme.is_dark() { 0.70 } else { 0.555 };
    Lch::new(lightness, HUE_SWATCH_CHROMA, hue_degrees)
        .fitted()
        .to_rgb()
}

/// How a background colour is shown where it is chosen, at full strength on every theme.
#[must_use]
pub fn background_swatch(colour: BackgroundColour) -> Rgb {
    let chroma = 0.16 * colour.vividness;
    Lch::new(0.68, chroma, colour.hue_degrees).colour().to_rgb()
}
