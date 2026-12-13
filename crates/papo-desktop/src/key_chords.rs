//! Which chords make Papo's own keys on each platform (`docs/design.md` §12): the primary key
//! is ⌘ on macOS and Ctrl elsewhere, and where §12's macOS column writes a key differently, its
//! chord is here.
//!
//! Rune reports the primary key as `cmd` together with the key itself: ⌘ as `cmd` and `logo` on
//! macOS, Ctrl as `cmd` and `ctrl` elsewhere (`rune::Mods`). So "no other modifier" means no
//! Control on macOS and no Super elsewhere; a check that refuses `logo` everywhere refuses every
//! ⌘ key on a Mac.
//!
//! Owns matching a key to one of Papo's chords, and making each chord's key event (`press`);
//! what each key does is its handler's.

use rune::{Key, KeyEvent, Mods};

/// Whether this build follows §12's macOS column.
const MAC: bool = cfg!(target_os = "macos");

/// The primary key is held, and no modifier that isn't part of it (Alt and Shift aside).
fn primary(mods: Mods) -> bool {
    if MAC {
        mods.cmd && !mods.ctrl
    } else {
        (mods.cmd || mods.ctrl) && !mods.logo
    }
}

/// The primary key alone: ⌘ on macOS, Ctrl elsewhere.
pub(crate) fn primary_only(mods: Mods) -> bool {
    primary(mods) && !mods.alt && !mods.shift
}

/// The primary key with Shift (⌘⇧ on macOS, Ctrl+⇧ elsewhere).
pub(crate) fn primary_shift(mods: Mods) -> bool {
    primary(mods) && mods.shift && !mods.alt
}

/// The primary key without Alt, Shift either way: keys whose symbol may need Shift (⌘?, ⌘+).
pub(crate) fn primary_maybe_shift(mods: Mods) -> bool {
    primary(mods) && !mods.alt
}

/// Physical Control alone, Shift either way: ⌃Tab steps servers on every platform.
fn control(mods: Mods) -> bool {
    let other = if MAC {
        mods.cmd || mods.logo
    } else {
        mods.logo
    };
    mods.ctrl && !mods.alt && !other
}

/// Alt (⌥) with nothing else but, where asked, Shift and the primary key.
fn alt_with(mods: Mods, shift: bool, primary_held: bool) -> bool {
    let primary_ok = if primary_held {
        primary(mods)
    } else {
        !(mods.cmd || mods.ctrl || mods.logo)
    };
    mods.alt && mods.shift == shift && primary_ok
}

/// ↑ as -1, ↓ as 1.
fn vertical(key: &Key) -> Option<isize> {
    match key {
        Key::Up => Some(-1),
        Key::Down => Some(1),
        _ => None,
    }
}

/// The previous or next channel: Alt+↑ / Alt+↓, and ⌥⌘↑ / ⌥⌘↓ on macOS, where ⌥↑ moves by
/// paragraph in text.
pub(crate) fn channel_step(key: &KeyEvent) -> Option<isize> {
    if alt_with(key.mods, false, MAC) {
        vertical(&key.key)
    } else {
        None
    }
}

/// The previous or next unread channel: Alt+⇧↑ / Alt+⇧↓, and ⇧⌥⌘↑ / ⇧⌥⌘↓ on macOS.
pub(crate) fn unread_step(key: &KeyEvent) -> Option<isize> {
    if alt_with(key.mods, true, MAC) {
        vertical(&key.key)
    } else {
        None
    }
}

/// Back (false) or forward (true) through a server's channels: Alt+← / Alt+→, and ⌘[ / ⌘] on
/// macOS.
pub(crate) fn history_step(key: &KeyEvent) -> Option<bool> {
    if MAC {
        if !primary_only(key.mods) {
            return None;
        }
        return if key.is_command('[') {
            Some(false)
        } else if key.is_command(']') {
            Some(true)
        } else {
            None
        };
    }
    if !alt_with(key.mods, false, false) {
        return None;
    }
    match key.key {
        Key::Left => Some(false),
        Key::Right => Some(true),
        _ => None,
    }
}

/// The next (1) or previous (-1) server, as tabs: Ctrl+Tab / Ctrl+⇧Tab everywhere (⌃ on macOS),
/// Ctrl+PgDn / Ctrl+PgUp off macOS, ⌘⇧] / ⌘⇧[ on macOS.
pub(crate) fn server_step(key: &KeyEvent) -> Option<isize> {
    let mods = key.mods;
    if control(mods) && key.key == Key::Tab {
        return Some(if mods.shift { -1 } else { 1 });
    }
    if MAC {
        if !primary_shift(mods) {
            return None;
        }
        // Shift may give the bracket's shifted symbol.
        return if key.is_command(']') || key.is_command('}') {
            Some(1)
        } else if key.is_command('[') || key.is_command('{') {
            Some(-1)
        } else {
            None
        };
    }
    if !control(mods) || mods.shift {
        return None;
    }
    match key.key {
        Key::PageDown => Some(1),
        Key::PageUp => Some(-1),
        _ => None,
    }
}

/// Full screen: F11, and ⌃⌘F on macOS.
pub(crate) fn full_screen(key: &KeyEvent) -> bool {
    if MAC {
        let mods = key.mods;
        return mods.cmd && mods.ctrl && !mods.alt && !mods.shift && key.is_command('f');
    }
    key.key == Key::Function(11) && key.mods == Mods::default()
}

/// Delete on a focused message: Delete (Shift aside), and on macOS ⌫ or ⌘⌫ too, as Mac
/// keyboards have no Delete key of their own (fn+⌫ makes it) and Finder deletes with ⌘⌫.
pub(crate) fn deletes(key: &KeyEvent) -> bool {
    let mods = key.mods;
    match key.key {
        Key::Delete => !(mods.cmd || mods.ctrl || mods.alt || mods.logo),
        Key::Backspace => MAC && (mods == Mods::default() || primary_only(mods)),
        _ => false,
    }
}

/// The primary key as Rune reports it on this platform (a menu replays Papo's keys with it).
pub(crate) fn primary_mods() -> Mods {
    Mods {
        cmd: true,
        ctrl: !MAC,
        logo: MAC,
        ..Mods::default()
    }
}

/// Papo's keys as this platform's keyboard sends them: what a menu item replays
/// (`app_menus`), and what tests press.
pub(crate) mod press {
    use rune::{Key, KeyEvent, Mods};

    use super::{MAC, primary_mods};

    /// The primary key with `letter`: Ctrl+K, or ⌘K on macOS.
    pub(crate) fn primary(letter: char) -> KeyEvent {
        KeyEvent {
            key: Key::Command(letter),
            mods: primary_mods(),
        }
    }

    /// Alt, with Shift if asked, and on macOS with ⌘ too: the channel keys' modifiers.
    pub(crate) fn alt(shift: bool) -> Mods {
        let primary = if MAC { primary_mods() } else { Mods::default() };
        Mods {
            alt: true,
            shift,
            ..primary
        }
    }

    fn arrow(by: isize) -> Key {
        if by < 0 { Key::Up } else { Key::Down }
    }

    /// The previous (-1) or next (1) channel's key.
    pub(crate) fn channel(by: isize) -> KeyEvent {
        KeyEvent {
            key: arrow(by),
            mods: alt(false),
        }
    }

    /// The previous (-1) or next (1) unread channel's key.
    pub(crate) fn unread(by: isize) -> KeyEvent {
        KeyEvent {
            key: arrow(by),
            mods: alt(true),
        }
    }

    /// Back (false) or forward (true): Alt+← / Alt+→, or ⌘[ / ⌘] on macOS.
    pub(crate) fn history(forward: bool) -> KeyEvent {
        if MAC {
            return primary(if forward { ']' } else { '[' });
        }
        KeyEvent {
            key: if forward { Key::Right } else { Key::Left },
            mods: alt(false),
        }
    }

    /// The primary key and Shift with `letter`: Ctrl+⇧M, or ⌘⇧M on macOS.
    pub(crate) fn primary_shift(letter: char) -> KeyEvent {
        KeyEvent {
            key: Key::Command(letter),
            mods: Mods {
                shift: true,
                ..primary_mods()
            },
        }
    }

    /// Full screen: F11, or ⌃⌘F on macOS.
    pub(crate) fn full_screen() -> KeyEvent {
        if MAC {
            return KeyEvent {
                key: Key::Command('f'),
                mods: Mods {
                    ctrl: true,
                    ..primary_mods()
                },
            };
        }
        KeyEvent {
            key: Key::Function(11),
            mods: Mods::default(),
        }
    }

    /// The next server (Ctrl+Tab, ⌃Tab), or the previous one with Shift.
    #[cfg(test)]
    pub(crate) fn server(back: bool) -> KeyEvent {
        KeyEvent {
            key: Key::Tab,
            mods: Mods {
                ctrl: true,
                cmd: !MAC,
                shift: back,
                ..Mods::default()
            },
        }
    }
}

#[cfg(test)]
mod tests {
    //! The chords as Rune reports them on this platform.

    use super::*;

    fn key(key: Key, mods: Mods) -> KeyEvent {
        KeyEvent { key, mods }
    }

    fn with(shift: bool, alt: bool) -> Mods {
        Mods {
            shift,
            alt,
            ..primary_mods()
        }
    }

    #[test]
    fn the_primary_key_is_the_platform_s_with_nothing_foreign() {
        assert!(primary_only(primary_mods()));
        assert!(primary_shift(with(true, false)));
        assert!(!primary_only(with(true, false)));
        assert!(!primary_only(with(false, true)));
        // The other of ⌘ and Ctrl, held too, is not the primary key alone.
        let both = Mods {
            ctrl: true,
            logo: true,
            ..primary_mods()
        };
        assert!(!primary_only(both));
        assert!(!primary_only(Mods::default()));
    }

    #[test]
    fn channels_and_unread_step_on_each_platform_s_chord() {
        let alt = Mods {
            alt: true,
            ..Mods::default()
        };
        let alt_primary = with(false, true);
        let (on, off) = if MAC {
            (alt_primary, alt)
        } else {
            (alt, alt_primary)
        };
        assert_eq!(channel_step(&key(Key::Up, on)), Some(-1));
        assert_eq!(channel_step(&key(Key::Down, on)), Some(1));
        assert_eq!(channel_step(&key(Key::Up, off)), None);
        let unread = Mods { shift: true, ..on };
        assert_eq!(unread_step(&key(Key::Down, unread)), Some(1));
        assert_eq!(channel_step(&key(Key::Down, unread)), None);
    }

    #[test]
    fn back_forward_servers_and_full_screen_follow_the_platform() {
        if MAC {
            let primary = primary_mods();
            assert_eq!(history_step(&key(Key::Command('['), primary)), Some(false));
            assert_eq!(history_step(&key(Key::Command(']'), primary)), Some(true));
            let shift = with(true, false);
            assert_eq!(server_step(&key(Key::Command('}'), shift)), Some(1));
            assert_eq!(server_step(&key(Key::Command('['), shift)), Some(-1));
            let control_command = Mods {
                ctrl: true,
                ..primary_mods()
            };
            assert!(full_screen(&key(Key::Command('f'), control_command)));
        } else {
            let alt = Mods {
                alt: true,
                ..Mods::default()
            };
            assert_eq!(history_step(&key(Key::Left, alt)), Some(false));
            assert_eq!(history_step(&key(Key::Right, alt)), Some(true));
            assert_eq!(server_step(&key(Key::PageDown, primary_mods())), Some(1));
            assert!(full_screen(&key(Key::Function(11), Mods::default())));
        }
        // ⌃Tab steps servers on every platform.
        let control = Mods {
            ctrl: true,
            cmd: !MAC,
            ..Mods::default()
        };
        assert_eq!(server_step(&key(Key::Tab, control)), Some(1));
        let back = Mods {
            shift: true,
            ..control
        };
        assert_eq!(server_step(&key(Key::Tab, back)), Some(-1));
    }

    #[test]
    fn delete_deletes_and_on_a_mac_backspace_too() {
        assert!(deletes(&key(Key::Delete, Mods::default())));
        let shift = Mods {
            shift: true,
            ..Mods::default()
        };
        assert!(deletes(&key(Key::Delete, shift)), "Shift aside");
        assert!(!deletes(&key(Key::Delete, primary_mods())));
        assert_eq!(deletes(&key(Key::Backspace, Mods::default())), MAC);
        assert_eq!(deletes(&key(Key::Backspace, primary_mods())), MAC);
        assert!(!deletes(&key(Key::Text("x".into()), Mods::default())));
    }
}
