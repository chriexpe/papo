//! The app's menus (`docs/design.md` §8, macOS (D12)): Papo's own actions in a Go, a Message
//! and a Window menu, and Settings…, beside the system's standard menus (`App::standard_menus`:
//! the app menu, Edit, Window) in the macOS menu bar; on Linux Rune exports them to the
//! desktop's global menu (KDE Plasma's, over dbusmenu), where there is one.
//!
//! Every item is one of Papo's keys (§12): picking it replays that key through the shell's own
//! key path (`Shell::on_key`), so it does exactly what the key does, with the same guards, and
//! nothing when the key would do nothing. The key itself still reaches the window first
//! (`MenuItem::keys_first`). Bold and Italic act on the message field, as their keys do there.
//!
//! Owns the items, their words and their keys; what each does is its key's handler's.

use papo_sdk_ui::message_content::SelectionFormat;
use rune::{KeyEvent, MenuItem, Shortcut, Tx};

use crate::key_chords::press;
use crate::shell::Shell;
use crate::strings;

/// Which top-level menu an item is in.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Menu {
    /// The app menu on macOS (Papo); a "Papo" menu elsewhere.
    App,
    Go,
    Message,
    Window,
}

/// What picking an item does.
#[derive(Clone, Debug)]
enum Act {
    /// Replays this key.
    Key(KeyEvent),
    /// Wraps the field's selection in bold or italic.
    Format(SelectionFormat),
}

/// One item: its menu, id, words, accelerator on macOS and elsewhere (as Rune parses them), and
/// what picking it does.
struct Spec {
    menu: Menu,
    id: &'static str,
    title: fn() -> &'static str,
    mac: &'static str,
    other: &'static str,
    act: fn() -> Act,
}

/// Whether this build follows §12's macOS column.
const MAC: bool = cfg!(target_os = "macos");

/// Every item, in menu order.
const SPECS: [Spec; 24] = [
    Spec {
        menu: Menu::App,
        id: "settings",
        title: strings::menu_settings,
        mac: "mod+comma",
        other: "mod+comma",
        act: || Act::Key(press::primary(',')),
    },
    Spec {
        menu: Menu::Go,
        id: "jump",
        title: strings::menu_jump,
        mac: "mod+k",
        other: "mod+k",
        act: || Act::Key(press::primary('k')),
    },
    Spec {
        menu: Menu::Go,
        id: "direct",
        title: strings::menu_direct,
        mac: "mod+shift+d",
        other: "mod+shift+d",
        act: || Act::Key(press::primary_shift('d')),
    },
    Spec {
        menu: Menu::Go,
        id: "search",
        title: strings::menu_search,
        mac: "mod+f",
        other: "mod+f",
        act: || Act::Key(press::primary('f')),
    },
    Spec {
        menu: Menu::Go,
        id: "pins",
        title: strings::menu_pins,
        mac: "mod+p",
        other: "mod+p",
        act: || Act::Key(press::primary('p')),
    },
    Spec {
        menu: Menu::Go,
        id: "members",
        title: strings::menu_members,
        mac: "mod+u",
        other: "mod+u",
        act: || Act::Key(press::primary('u')),
    },
    Spec {
        menu: Menu::Go,
        id: "channel-previous",
        title: strings::menu_channel_previous,
        mac: "alt+mod+up",
        other: "alt+up",
        act: || Act::Key(press::channel(-1)),
    },
    Spec {
        menu: Menu::Go,
        id: "channel-next",
        title: strings::menu_channel_next,
        mac: "alt+mod+down",
        other: "alt+down",
        act: || Act::Key(press::channel(1)),
    },
    Spec {
        menu: Menu::Go,
        id: "unread-previous",
        title: strings::menu_unread_previous,
        mac: "alt+shift+mod+up",
        other: "alt+shift+up",
        act: || Act::Key(press::unread(-1)),
    },
    Spec {
        menu: Menu::Go,
        id: "unread-next",
        title: strings::menu_unread_next,
        mac: "alt+shift+mod+down",
        other: "alt+shift+down",
        act: || Act::Key(press::unread(1)),
    },
    Spec {
        menu: Menu::Go,
        id: "back",
        title: strings::menu_back,
        mac: "mod+bracketleft",
        other: "alt+left",
        act: || Act::Key(press::history(false)),
    },
    Spec {
        menu: Menu::Go,
        id: "forward",
        title: strings::menu_forward,
        mac: "mod+bracketright",
        other: "alt+right",
        act: || Act::Key(press::history(true)),
    },
    Spec {
        menu: Menu::Message,
        id: "attach",
        title: strings::menu_attach,
        mac: "mod+o",
        other: "mod+o",
        act: || Act::Key(press::primary('o')),
    },
    Spec {
        menu: Menu::Message,
        id: "emoji",
        title: strings::menu_emoji,
        mac: "mod+e",
        other: "mod+e",
        act: || Act::Key(press::primary('e')),
    },
    Spec {
        menu: Menu::Message,
        id: "gifs",
        title: strings::menu_gifs,
        mac: "mod+g",
        other: "mod+g",
        act: || Act::Key(press::primary('g')),
    },
    Spec {
        menu: Menu::Message,
        id: "bold",
        title: strings::menu_bold,
        mac: "mod+b",
        other: "mod+b",
        act: || Act::Format(SelectionFormat::Bold),
    },
    Spec {
        menu: Menu::Message,
        id: "italic",
        title: strings::menu_italic,
        mac: "mod+i",
        other: "mod+i",
        act: || Act::Format(SelectionFormat::Italic),
    },
    Spec {
        menu: Menu::Message,
        id: "microphone",
        title: strings::menu_microphone,
        mac: "mod+shift+m",
        other: "mod+shift+m",
        act: || Act::Key(press::primary_shift('m')),
    },
    Spec {
        menu: Menu::Message,
        id: "sound",
        title: strings::menu_sound,
        mac: "mod+shift+h",
        other: "mod+shift+h",
        act: || Act::Key(press::primary_shift('h')),
    },
    Spec {
        menu: Menu::Window,
        id: "text-larger",
        title: strings::menu_text_larger,
        mac: "mod+equal",
        other: "mod+equal",
        act: || Act::Key(press::primary('=')),
    },
    Spec {
        menu: Menu::Window,
        id: "text-smaller",
        title: strings::menu_text_smaller,
        mac: "mod+minus",
        other: "mod+minus",
        act: || Act::Key(press::primary('-')),
    },
    Spec {
        menu: Menu::Window,
        id: "text-default",
        title: strings::menu_text_default,
        mac: "mod+0",
        other: "mod+0",
        act: || Act::Key(press::primary('0')),
    },
    Spec {
        menu: Menu::Window,
        id: "full-screen",
        title: strings::menu_full_screen,
        mac: "ctrl+mod+f",
        other: "f11",
        act: || Act::Key(press::full_screen()),
    },
    Spec {
        menu: Menu::Window,
        id: "shortcuts",
        title: strings::menu_shortcuts,
        mac: "mod+slash",
        other: "mod+slash",
        act: || Act::Key(press::primary('/')),
    },
];

impl Spec {
    /// The accelerator on this platform.
    fn keys(&self) -> &'static str {
        if MAC { self.mac } else { self.other }
    }
}

/// The menus in the language in use; an item whose keys don't parse is left out (logged).
pub(crate) fn items() -> Vec<MenuItem<Shell>> {
    SPECS.iter().filter_map(item).collect()
}

/// One entry as a Rune item.
fn item(spec: &Spec) -> Option<MenuItem<Shell>> {
    let keys: Shortcut = spec
        .keys()
        .parse()
        .inspect_err(|error| log::warn!("menu item {} has no keys: {error}", spec.id))
        .ok()?;
    let act = (spec.act)();
    let made = MenuItem::with_action((spec.title)(), move |shell: &mut Shell, tx: &mut Tx| {
        run(shell, &act, tx);
    })
    .id(spec.id)
    .key_equivalent(keys)
    .keys_first();
    Some(match menu_name(spec.menu) {
        Some(name) => made.menu(name),
        None => made,
    })
}

/// The menu an item goes in; none for the app menu on macOS (its default place).
fn menu_name(menu: Menu) -> Option<&'static str> {
    match menu {
        Menu::App if MAC => None,
        Menu::App => Some(strings::menu_papo()),
        Menu::Go => Some(strings::menu_go()),
        Menu::Message => Some(strings::menu_message()),
        Menu::Window => Some(strings::menu_window()),
    }
}

/// Does what the item's key does.
fn run(shell: &mut Shell, act: &Act, tx: &mut Tx) {
    match act {
        Act::Key(event) => {
            shell.on_key(event, tx);
        }
        Act::Format(format) => shell.format_from_menu(format, tx),
    }
}

/// Picks item `id`, as the menu would.
#[cfg(any(test, windows))]
pub(crate) fn pick(shell: &mut Shell, id: &str, tx: &mut Tx) {
    let Some(spec) = SPECS.iter().find(|spec| spec.id == id) else {
        return;
    };
    run(shell, &(spec.act)(), tx);
}

#[cfg(windows)]
mod caption;
#[cfg(windows)]
pub(crate) use caption::titlebar;

#[cfg(test)]
mod tests {
    //! Every item's keys parse on this platform, and each is one of Papo's keys.

    use super::*;

    #[test]
    fn every_item_has_keys_both_platforms_accept_and_ids_are_unique() {
        let mut ids: Vec<_> = SPECS.iter().map(|spec| spec.id).collect();
        ids.sort_unstable();
        ids.dedup();
        assert_eq!(ids.len(), SPECS.len(), "unique ids");
        for spec in &SPECS {
            for (platform, keys) in [
                (rune::KeyPlatform::Mac, spec.mac),
                (rune::KeyPlatform::current(), spec.other),
            ] {
                assert!(
                    Shortcut::parse_on(keys, platform).is_ok(),
                    "{}: {keys}",
                    spec.id
                );
            }
        }
        assert_eq!(items().len(), SPECS.len());
    }
}
