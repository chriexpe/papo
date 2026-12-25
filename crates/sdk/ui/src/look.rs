//! Papo's look on a phone: the four themes, the accent, the background colours and the
//! highlights' hues a person chooses, and the colours that follow from them, fitted so that
//! text stays readable on every surface. Owns the rules; storing a choice, following the system
//! and drawing are the client's.

mod background;
mod colour;
mod floors;
mod palette;
mod presets;
mod theme;

#[cfg(test)]
mod tests;

pub use background::{Accent, Background, BackgroundColour, HighlightHues, MAX_BACKGROUND_COLOURS};
pub use palette::{
    LookChoice, PhoneLook, PhonePalette, Rgb, accent_swatch, background_swatch, hue_swatch,
};
pub use presets::BackgroundPreset;
pub use theme::Theme;
