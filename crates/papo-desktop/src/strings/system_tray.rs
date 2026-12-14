//! The strings of the system tray and of General › System (`docs/design.md`
//! §8, D9 additions): the tray's tooltip and menu, Close to tray and its
//! line without a tray, Start at login and Start in the tray, and the tray
//! counter's row; and a call's on leaving the app (§17.8): the tray in a
//! call, "Leave the call and quit?" and the first close to the tray. The
//! catalog entries are `tray.*`, `call.quit_*`, `call.tray_*` and the rows'
//! keys.

use super::{I18N, Key, catalog};

/// The tray's tooltip while nothing is unread.
pub(crate) fn tray_tooltip() -> &'static str {
    text!("tray.tooltip")
}

/// The tray's tooltip with its count, as the badge writes it ("3", "99+").
pub(crate) fn tray_tooltip_count(count: &str) -> String {
    template!("tray.tooltip_count", "count" => count)
}

/// The tray's tooltip with a count of exactly one.
pub(crate) fn tray_tooltip_one() -> &'static str {
    text!("tray.tooltip_one")
}

/// The tray's tooltip while something is unread but nothing counts.
pub(crate) fn tray_tooltip_unread() -> &'static str {
    text!("tray.tooltip_unread")
}

/// The tray menu's first item while the window is hidden.
pub(crate) fn tray_open() -> &'static str {
    text!("tray.open")
}

/// The tray menu's first item while the window shows.
pub(crate) fn tray_hide() -> &'static str {
    text!("tray.hide")
}

/// General › System's group.
pub(crate) fn settings_group_system() -> &'static str {
    text!("settings.group_system")
}

/// Close to tray, and its lines with and without a tray.
#[cfg(not(target_os = "macos"))]
pub(crate) fn settings_close_to_tray() -> &'static str {
    text!("settings.close_to_tray")
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn settings_close_to_tray_sub() -> &'static str {
    text!("settings.close_to_tray_sub")
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn settings_close_to_tray_none() -> &'static str {
    if cfg!(windows) {
        text!("settings.close_to_tray_none_windows")
    } else {
        text!("settings.close_to_tray_none")
    }
}

/// Start at login, and the line when it could not be changed.
pub(crate) fn settings_start_at_login() -> &'static str {
    text!("settings.start_at_login")
}

pub(crate) fn settings_start_at_login_failed() -> &'static str {
    text!("settings.start_at_login_failed")
}

/// Start at login's line while the system asks the person, and after they say no.
pub(crate) fn settings_start_at_login_waiting() -> &'static str {
    if cfg!(target_os = "macos") {
        text!("settings.start_at_login_waiting_mac")
    } else if cfg!(windows) {
        text!("settings.start_at_login_waiting_windows")
    } else {
        text!("settings.start_at_login_waiting")
    }
}

pub(crate) fn settings_start_at_login_declined() -> &'static str {
    text!("settings.start_at_login_declined")
}

/// Start in the tray, and its line.
pub(crate) fn settings_start_in_tray() -> &'static str {
    text!("settings.start_in_tray")
}

pub(crate) fn settings_start_in_tray_sub() -> &'static str {
    text!("settings.start_in_tray_sub")
}

/// Notifications › Tray counter, and its line.
pub(crate) fn settings_tray_counter() -> &'static str {
    // On macOS the count is on the menu bar's icon.
    if cfg!(target_os = "macos") {
        text!("settings.menu_bar_counter")
    } else {
        text!("settings.tray_counter")
    }
}

pub(crate) fn settings_tray_counter_sub() -> &'static str {
    text!("settings.tray_counter_sub")
}

/// The Notifications nav line while notifications and the counter are on.
pub(crate) fn settings_notifications_summary_tray() -> &'static str {
    if cfg!(target_os = "macos") {
        text!("settings.notifications_summary_menu_bar")
    } else {
        text!("settings.notifications_summary_tray")
    }
}

/// The tray menu's first line in a call: "In {channel} · {server}" (§17.8).
pub(crate) fn tray_in_call(channel: &str, server: &str) -> String {
    template!("tray.in_call", "channel" => channel, "server" => server)
}

/// The tray's tooltip while Papo is in a call.
pub(crate) fn tray_tooltip_call() -> &'static str {
    text!("tray.tooltip_call")
}

/// "Leave the call and quit?" (§17.8): its title, its line and its action.
pub(crate) fn call_quit_title() -> &'static str {
    text!("call.quit_title")
}

pub(crate) fn call_quit_body(channel: &str, server: &str) -> String {
    template!("call.quit_body", "channel" => channel, "server" => server)
}

pub(crate) fn call_quit_action() -> &'static str {
    text!("call.quit_action")
}

/// The notification the first time the window closes to the tray during a call (§17.8).
pub(crate) fn call_tray_title() -> &'static str {
    text!("call.tray_title")
}

pub(crate) fn call_tray_body(channel: &str) -> String {
    template!("call.tray_body", "channel" => channel)
}

/// macOS: General › System › Show in the menu bar.
#[cfg(target_os = "macos")]
pub(crate) fn settings_show_in_menu_bar() -> &'static str {
    text!("settings.show_in_menu_bar")
}

/// macOS: Show in the menu bar's summary.
#[cfg(target_os = "macos")]
pub(crate) fn settings_show_in_menu_bar_sub() -> &'static str {
    text!("settings.show_in_menu_bar_sub")
}

/// macOS: the menu bar menu's Quit Papo.
pub(crate) fn tray_quit_papo() -> &'static str {
    text!("tray.quit_papo")
}

/// macOS: closing the window in a call, the first time: leave it from the menu bar or the Dock.
pub(crate) fn call_tray_body_menu_bar(channel: &str) -> String {
    template!("call.tray_body_menu_bar", "channel" => channel)
}

/// Notifications, when macOS refused them.
pub(crate) fn settings_notifications_refused() -> &'static str {
    if cfg!(target_os = "windows") {
        text!("settings.windows_notifications_refused")
    } else {
        text!("settings.notifications_refused")
    }
}

/// Notifications › Open System Settings.
pub(crate) fn settings_open_system_settings() -> &'static str {
    if cfg!(target_os = "windows") {
        text!("settings.windows_open_system_settings")
    } else {
        text!("settings.open_system_settings")
    }
}

/// macOS: General › System › Start with the window hidden.
pub(crate) fn settings_start_hidden() -> &'static str {
    text!("settings.start_hidden")
}

/// macOS: Notifications › Dock badge.
#[cfg(any(target_os = "macos", target_os = "windows"))]
pub(crate) fn settings_dock_badge() -> &'static str {
    if cfg!(target_os = "windows") {
        text!("settings.windows_dock_badge")
    } else {
        text!("settings.dock_badge")
    }
}

/// macOS: Dock badge's Count, else dot.
#[cfg(any(target_os = "macos", target_os = "windows"))]
pub(crate) fn settings_dock_badge_count_else_dot() -> &'static str {
    text!("settings.dock_badge_count_else_dot")
}

/// macOS: Dock badge's Count only.
#[cfg(any(target_os = "macos", target_os = "windows"))]
pub(crate) fn settings_dock_badge_count_only() -> &'static str {
    text!("settings.dock_badge_count_only")
}

/// macOS: Dock badge's Dot only.
#[cfg(any(target_os = "macos", target_os = "windows"))]
pub(crate) fn settings_dock_badge_dot_only() -> &'static str {
    text!("settings.dock_badge_dot_only")
}

/// macOS: Dock badge's Off.
#[cfg(any(target_os = "macos", target_os = "windows"))]
pub(crate) fn settings_dock_badge_off() -> &'static str {
    text!("settings.dock_badge_off")
}
