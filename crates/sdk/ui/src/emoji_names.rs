//! What a server emoji can be called. The backend refuses a name that is too long or taken, and
//! takes some that nobody could ever write between colons. Owns those rules; the words for a
//! problem are the client's.

/// The most characters that the backend takes in an emoji's name.
pub const EMOJI_NAME_MOST_CHARS: usize = 32;

/// The most emoji that the backend keeps for a server.
pub const SERVER_EMOJI_MOST: usize = 500;

/// Why a name cannot be an emoji's.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EmojiNameProblem {
    /// Nothing but spaces.
    Empty,
    /// More than [`EMOJI_NAME_MOST_CHARS`].
    TooLong,
    /// A colon, a space or a control character: `:name:` ends at the first.
    Unwritable,
    /// Another emoji of the server has it. Upper and lower case differ, as on the backend.
    Taken,
}

/// What is wrong with `name` for a new emoji beside those of these `names`, if anything. Spaces
/// around it do not count.
#[must_use]
pub fn emoji_name_problem<'a>(
    name: &str,
    names: impl IntoIterator<Item = &'a str>,
) -> Option<EmojiNameProblem> {
    let name = name.trim();
    if name.is_empty() {
        return Some(EmojiNameProblem::Empty);
    }
    if name.chars().count() > EMOJI_NAME_MOST_CHARS {
        return Some(EmojiNameProblem::TooLong);
    }
    if name
        .chars()
        .any(|c| c == ':' || c.is_whitespace() || c.is_control())
    {
        return Some(EmojiNameProblem::Unwritable);
    }
    names
        .into_iter()
        .any(|taken| taken == name)
        .then_some(EmojiNameProblem::Taken)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn problem(name: &str) -> Option<EmojiNameProblem> {
        emoji_name_problem(name, ["cat", "café"])
    }

    #[test]
    fn a_name_is_what_can_be_written_between_colons() {
        assert_eq!(problem("party_parrot"), None);
        assert_eq!(problem("ação"), None);
        assert_eq!(problem("two words"), Some(EmojiNameProblem::Unwritable));
        assert_eq!(problem("a:b"), Some(EmojiNameProblem::Unwritable));
        assert_eq!(problem("  "), Some(EmojiNameProblem::Empty));
    }

    #[test]
    fn a_name_has_room_for_32_characters_and_is_there_once() {
        assert_eq!(problem(&"é".repeat(32)), None);
        assert_eq!(problem(&"é".repeat(33)), Some(EmojiNameProblem::TooLong));
        assert_eq!(problem(" cat "), Some(EmojiNameProblem::Taken));
        assert_eq!(problem("Cat"), None);
    }
}
