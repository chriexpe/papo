//! What a new server emoji can be called, how many a server keeps, and which GIF goes up as it is:
//! the same for every client. Native clients own the words for a problem.

use papo_sdk_ui as ui;
use papo_sdk_ui::sdk;

/// Why a name cannot be an emoji's.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiEmojiNameProblem {
    /// Nothing but spaces.
    Empty,
    /// More characters than the backend takes.
    TooLong,
    /// A colon, a space or a control character: `:name:` ends at the first.
    Unwritable,
    /// Another emoji of the server has it.
    Taken,
}

impl From<ui::EmojiNameProblem> for FfiEmojiNameProblem {
    fn from(value: ui::EmojiNameProblem) -> Self {
        match value {
            ui::EmojiNameProblem::Empty => Self::Empty,
            ui::EmojiNameProblem::TooLong => Self::TooLong,
            ui::EmojiNameProblem::Unwritable => Self::Unwritable,
            ui::EmojiNameProblem::Taken => Self::Taken,
        }
    }
}

/// How much the backend takes.
#[derive(Clone, Copy, uniffi::Record)]
pub struct FfiEmojiLimits {
    /// Characters in a name.
    pub name_chars: u32,
    /// Emoji on one server.
    pub emojis: u32,
    /// Bytes of a GIF that goes up unchanged when it is neither cut nor turned.
    pub unchanged_gif_bytes: u32,
    /// Pixels of the longer side of such a GIF.
    pub unchanged_gif_side_px: u32,
}

/// The same limits on every server.
#[uniffi::export]
#[must_use]
pub fn emoji_limits() -> FfiEmojiLimits {
    // All of them are small constants, far below the maximum.
    let count = |value| u32::try_from(value).unwrap_or(u32::MAX);
    FfiEmojiLimits {
        name_chars: count(ui::EMOJI_NAME_MOST_CHARS),
        emojis: count(ui::SERVER_EMOJI_MOST),
        unchanged_gif_bytes: count(sdk::FixedImage::Emoji.max_bytes()),
        unchanged_gif_side_px: sdk::FixedImage::UNCHANGED_SIDE_MOST,
    }
}

/// What is wrong with a name for a new emoji beside those that have these `names`, if anything.
/// Spaces around it do not count.
#[uniffi::export]
#[allow(
    clippy::needless_pass_by_value,
    reason = "UniFFI hands exported functions owned sequences."
)]
pub fn emoji_name_problem(name: &str, names: Vec<String>) -> Option<FfiEmojiNameProblem> {
    ui::emoji_name_problem(name, names.iter().map(String::as_str)).map(Into::into)
}
