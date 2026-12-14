//! The shortcuts sheet's rows: every key that works today, grouped as the
//! design reference groups them, Papo's keys and the system's apart. A key
//! comes onto the sheet with the slice that makes it work.

use crate::strings;

/// Keys pressed together, cap by cap ("Ctrl", "K").
pub(super) type Combo = &'static [&'static str];

/// One row: what it does, a note under it, then Papo's keys and the
/// system's, each a list of alternatives.
pub(super) struct Shortcut {
    pub(super) action: &'static str,
    pub(super) note: Option<&'static str>,
    pub(super) papo: &'static [Combo],
    pub(super) system: &'static [Combo],
}

/// A group of rows under its title.
pub(super) struct Group {
    pub(super) title: &'static str,
    pub(super) rows: Vec<Shortcut>,
}

/// Papo's or the system's keys on Linux and Windows, or on macOS (`docs/design.md` §12's
/// columns), as this build runs.
const fn on(elsewhere: &'static [Combo], mac: &'static [Combo]) -> &'static [Combo] {
    if cfg!(target_os = "macos") {
        mac
    } else {
        elsewhere
    }
}

const fn row_of(
    action: &'static str,
    papo: &'static [Combo],
    system: &'static [Combo],
) -> Shortcut {
    Shortcut {
        action,
        note: None,
        papo,
        system,
    }
}

const fn noted(
    action: &'static str,
    note: &'static str,
    papo: &'static [Combo],
    system: &'static [Combo],
) -> Shortcut {
    Shortcut {
        action,
        note: Some(note),
        papo,
        system,
    }
}

/// Every group, in the reference's order.
pub(super) fn groups() -> Vec<Group> {
    vec![
        anywhere(),
        calls(),
        panels(),
        composer(),
        message(),
        viewer(),
        menus(),
        window(),
    ]
}

fn calls() -> Group {
    Group {
        title: strings::shortcuts_calls(),
        rows: vec![
            row_of(
                strings::settings_shortcut_mic(),
                on(&[&["Ctrl", "⇧", "M"]], &[&["⇧", "⌘", "M"]]),
                &[],
            ),
            row_of(
                strings::settings_shortcut_sound(),
                on(&[&["Ctrl", "⇧", "H"]], &[&["⇧", "⌘", "H"]]),
                &[],
            ),
        ],
    }
}

fn anywhere() -> Group {
    Group {
        title: strings::shortcuts_anywhere(),
        rows: vec![
            row_of(
                strings::shortcuts_jump(),
                on(&[&["Ctrl", "K"]], &[&["⌘", "K"]]),
                &[],
            ),
            row_of(
                strings::shortcuts_server_number(),
                on(&[&["Ctrl", "1 – 9"]], &[&["⌘", "1 – 9"]]),
                &[],
            ),
            noted(
                strings::shortcuts_server_step(),
                strings::shortcuts_server_step_note(),
                &[],
                on(
                    &[
                        &["Ctrl", "Tab"],
                        &["Ctrl", "⇧", "Tab"],
                        &["Ctrl", "PgDn"],
                        &["Ctrl", "PgUp"],
                    ],
                    &[
                        &["⌃", "Tab"],
                        &["⌃", "⇧", "Tab"],
                        &["⇧", "⌘", "]"],
                        &["⇧", "⌘", "["],
                    ],
                ),
            ),
            row_of(
                strings::shortcuts_channel_step(),
                on(
                    &[&["Alt", "↑"], &["Alt", "↓"]],
                    &[&["⌥", "⌘", "↑"], &["⌥", "⌘", "↓"]],
                ),
                &[],
            ),
            row_of(
                strings::shortcuts_unread_step(),
                on(
                    &[&["Alt", "⇧", "↑"], &["Alt", "⇧", "↓"]],
                    &[&["⇧", "⌥", "⌘", "↑"], &["⇧", "⌥", "⌘", "↓"]],
                ),
                &[],
            ),
            row_of(
                strings::shortcuts_history(),
                &[],
                on(&[&["Alt", "←"], &["Alt", "→"]], &[&["⌘", "["], &["⌘", "]"]]),
            ),
            row_of(
                strings::direct_title(),
                on(&[&["Ctrl", "⇧", "D"]], &[&["⇧", "⌘", "D"]]),
                &[],
            ),
            row_of(
                strings::shortcuts_title(),
                on(&[&["Ctrl", "/"]], &[&["⌘", "/"]]),
                on(&[&["F1"], &["Ctrl", "?"]], &[&["⌘", "?"]]),
            ),
            row_of(strings::shortcuts_region(), &[], &[&["F6"], &["⇧", "F6"]]),
        ],
    }
}

fn panels() -> Group {
    Group {
        title: strings::shortcuts_panels(),
        rows: vec![
            row_of(
                strings::search_title(),
                &[],
                on(&[&["Ctrl", "F"]], &[&["⌘", "F"]]),
            ),
            row_of(
                strings::pins_title(),
                on(&[&["Ctrl", "P"]], &[&["⌘", "P"]]),
                &[],
            ),
            row_of(
                strings::shortcuts_members(),
                on(&[&["Ctrl", "U"]], &[&["⌘", "U"]]),
                &[],
            ),
            noted(
                strings::shortcuts_sidebar(),
                strings::shortcuts_sidebar_note(),
                on(&[&["Ctrl", "\\"]], &[&["⌘", "\\"]]),
                &[],
            ),
            row_of(strings::shortcuts_close_top(), &[], &[&["Esc"]]),
        ],
    }
}

fn composer() -> Group {
    Group {
        title: strings::shortcuts_composer(),
        rows: vec![
            noted(
                strings::shortcuts_send(),
                strings::shortcuts_send_note(),
                on(&[&["Enter"]], &[&["Return"]]),
                &[],
            ),
            row_of(
                strings::shortcuts_send_always(),
                on(&[&["Ctrl", "Enter"]], &[&["⌘", "Return"]]),
                &[],
            ),
            noted(
                strings::shortcuts_into_conversation(),
                strings::shortcuts_into_conversation_note(),
                on(&[&["Ctrl", "↑"]], &[&["⌘", "↑"]]),
                on(&[&["⇧", "Tab"], &["F6"]], &[&["⇧", "Tab"]]),
            ),
            noted(
                strings::shortcuts_edit_newest(),
                strings::shortcuts_field_empty(),
                &[&["↑"]],
                &[],
            ),
            row_of(strings::shortcuts_cancel_mode(), &[&["Esc"]], &[]),
            row_of(
                strings::shortcuts_emoji(),
                on(&[&["Ctrl", "E"]], &[&["⌘", "E"]]),
                &[],
            ),
            row_of(
                strings::shortcuts_gif(),
                on(&[&["Ctrl", "G"]], &[&["⌘", "G"]]),
                &[],
            ),
            row_of(
                strings::shortcuts_fav_picker(),
                on(&[&["Ctrl", "D"]], &[&["⌘", "D"]]),
                &[],
            ),
            row_of(
                strings::shortcuts_bold_italic(),
                &[],
                on(
                    &[&["Ctrl", "B"], &["Ctrl", "I"]],
                    &[&["⌘", "B"], &["⌘", "I"]],
                ),
            ),
            #[cfg(windows)]
            row_of(strings::shortcuts_undo(), &[], &[&["Ctrl", "Z"]]),
            #[cfg(windows)]
            row_of(
                strings::shortcuts_redo(),
                &[],
                &[&["Ctrl", "Y"], &["Ctrl", "⇧", "Z"]],
            ),
            #[cfg(not(windows))]
            row_of(
                strings::shortcuts_undo(),
                &[],
                on(
                    &[&["Ctrl", "Z"], &["Ctrl", "⇧", "Z"]],
                    &[&["⌘", "Z"], &["⇧", "⌘", "Z"]],
                ),
            ),
        ],
    }
}

fn message() -> Group {
    Group {
        title: strings::shortcuts_message(),
        rows: vec![
            row_of(
                strings::shortcuts_move(),
                &[],
                &[&["↑"], &["↓"], &["Home"], &["End"]],
            ),
            row_of(
                strings::shortcuts_open_menu(),
                on(&[&["Enter"]], &[&["Return"]]),
                on(&[&["⇧", "F10"], &["Menu"]], &[]),
            ),
            row_of(
                strings::shortcuts_reply_edit_pin(),
                &[&["R"], &["E"], &["P"]],
                &[],
            ),
            row_of(strings::shortcuts_fav_message(), &[&["S"]], &[]),
            row_of(
                strings::shortcuts_react_top(),
                &[&["1"], &["2"], &["3"]],
                &[],
            ),
            row_of(strings::shortcuts_add_reaction(), &[&["+"]], &[]),
            row_of(
                strings::shortcuts_copy_select(),
                &[],
                on(
                    &[&["Ctrl", "C"], &["Ctrl", "A"]],
                    &[&["⌘", "C"], &["⌘", "A"]],
                ),
            ),
            row_of(
                strings::shortcuts_delete(),
                &[],
                on(&[&["Delete"]], &[&["⌫"], &["⌘", "⌫"]]),
            ),
            row_of(strings::shortcuts_open_media(), &[&["O"]], &[]),
            row_of(strings::shortcuts_video_play(), &[&["K"]], &[&["Space"]]),
            row_of(strings::shortcuts_video_sound(), &[&["M"]], &[]),
            row_of(strings::shortcuts_video_full_screen(), &[&["F"]], &[]),
            row_of(strings::shortcuts_back_to_composer(), &[&["Esc"]], &[]),
        ],
    }
}

fn viewer() -> Group {
    Group {
        title: strings::shortcuts_viewer(),
        rows: vec![
            row_of(strings::viewer_prev(), &[], &[&["←"]]),
            row_of(strings::viewer_next(), &[], &[&["→"]]),
            row_of(
                strings::viewer_zoom_in(),
                &[&["+"]],
                on(&[&["Ctrl", "="]], &[&["⌘", "="]]),
            ),
            row_of(
                strings::viewer_zoom_out(),
                &[&["−"]],
                on(&[&["Ctrl", "-"]], &[&["⌘", "-"]]),
            ),
            row_of(
                strings::viewer_zoom_fit(),
                &[&["0"]],
                on(&[&["Ctrl", "0"]], &[&["⌘", "0"]]),
            ),
            row_of(
                strings::viewer_fullscreen(),
                &[&["F"]],
                on(&[&["F11"]], &[&["⌃", "⌘", "F"]]),
            ),
            row_of(strings::shortcuts_play_pause(), &[&["K"]], &[&["Space"]]),
            row_of(strings::shortcuts_seek_10(), &[&["J"], &["L"]], &[]),
            row_of(strings::shortcuts_sound(), &[&["M"]], &[]),
            row_of(
                strings::viewer_copy(),
                &[],
                on(&[&["Ctrl", "C"]], &[&["⌘", "C"]]),
            ),
            row_of(
                strings::viewer_save(),
                &[],
                on(&[&["Ctrl", "S"]], &[&["⌘", "S"]]),
            ),
            row_of(strings::viewer_close(), &[], &[&["Esc"]]),
        ],
    }
}

fn menus() -> Group {
    Group {
        title: strings::shortcuts_menus(),
        rows: vec![
            row_of(
                strings::shortcuts_list_move(),
                &[],
                &[&["↑"], &["↓"], &["Home"], &["End"]],
            ),
            row_of(strings::shortcuts_letter(), &[], &[&["a – z"]]),
            row_of(
                strings::shortcuts_run(),
                &[],
                on(
                    &[&["Enter"], &["Space"], &["→"]],
                    &[&["Return"], &["Space"], &["→"]],
                ),
            ),
            row_of(strings::shortcuts_close_back(), &[], &[&["Esc"]]),
        ],
    }
}

fn window() -> Group {
    Group {
        title: strings::shortcuts_window(),
        rows: vec![
            row_of(
                strings::shortcuts_close_window(),
                &[],
                on(&[&["Ctrl", "W"]], &[&["⌘", "W"]]),
            ),
            row_of(
                strings::shortcuts_quit(),
                &[],
                on(&[&["Ctrl", "Q"]], &[&["⌘", "Q"]]),
            ),
            row_of(
                strings::shortcuts_full_screen(),
                &[],
                on(&[&["F11"]], &[&["⌃", "⌘", "F"]]),
            ),
        ],
    }
}

#[cfg(test)]
mod tests {
    use super::groups;

    #[test]
    #[cfg(windows)]
    fn windows_keycaps_match_the_editor_and_message_commands() {
        let groups = groups();
        let has = |action: &str, chord: &[&str]| {
            groups.iter().flat_map(|g| &g.rows).any(|row| {
                row.action == action && (row.papo.contains(&chord) || row.system.contains(&chord))
            })
        };
        assert!(has("Redo", &["Ctrl", "Y"]));
        assert!(has("Undo", &["Ctrl", "Z"]));
        assert!(has("Send", &["Enter"]));
        assert!(has("Delete (asks first)", &["Delete"]));
    }

    #[test]
    fn every_key_on_the_sheet_is_this_platform_s() {
        let caps: Vec<&str> = groups()
            .iter()
            .flat_map(|group| group.rows.iter())
            .flat_map(|row| row.papo.iter().chain(row.system.iter()))
            .flat_map(|combo| combo.iter().copied())
            .collect();
        let foreign = if cfg!(target_os = "macos") {
            ["Ctrl", "Alt", "Enter"]
        } else {
            ["⌘", "⌥", "Return"]
        };
        for cap in foreign {
            assert!(!caps.contains(&cap), "{cap} on this platform's sheet");
        }
    }
}
