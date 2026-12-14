//! Settings › Notifications (`docs/design.md` §8): Message notifications,
//! Notify mentions, Show the message in the notification and Sound, which
//! follow the account (`notifications.*`, as the server confirmed them),
//! then Channel notifications, which opens the server card where each
//! channel's mode is; and Tray counter, this device's, with Dock badge beside it on macOS.
//!
//! Owns this page's rows; saving a switch is the shell's
//! (`shell/settings_notifications`).

use papo_sdk::AccountNotifications;

use super::account::AccountFacts;
use super::{Context, Group, Kind, Row};
use crate::settings::RowId;
use crate::strings;

/// The nav row's line: whether notifications are on, once the account said.
pub(crate) fn notifications_summary(cx: &Context<'_>) -> String {
    match cx.account.and_then(|account| account.notifications) {
        Some(switches) if switches.enabled && cx.general.tray_counter && cx.system.tray_shown => {
            strings::settings_notifications_summary_tray().to_owned()
        }
        Some(switches) if switches.enabled => strings::settings_notifications_on().to_owned(),
        Some(_) => strings::settings_notifications_off().to_owned(),
        None => strings::settings_offline().to_owned(),
    }
}

pub(super) fn notifications(cx: &Context<'_>) -> Vec<Group> {
    let mut groups = Vec::new();
    // macOS refused them: said first, with the way to fix it (D12).
    if cx.system.notifications_refused {
        groups.push(Group {
            title: None,
            rows: vec![
                Row {
                    id: RowId::NotificationsRefused,
                    title: strings::settings_notifications_refused().to_owned(),
                    sub: None,
                    kind: Kind::Info,
                },
                Row {
                    id: RowId::OpenNotificationSettings,
                    title: strings::settings_open_system_settings().to_owned(),
                    sub: None,
                    kind: Kind::Action,
                },
            ],
        });
    }
    if let Some(account) = cx.account {
        groups.push(Group {
            title: None,
            rows: switches(account),
        });
    }
    let tray_counter = Row {
        id: RowId::TrayCounter,
        title: strings::settings_tray_counter().to_owned(),
        sub: Some(strings::settings_tray_counter_sub().to_owned()),
        kind: Kind::Switch(cx.general.tray_counter),
    };
    groups.push(Group {
        title: None,
        rows: std::iter::once(tray_counter)
            .chain(dock_badge(cx))
            .collect(),
    });
    groups.push(Group {
        title: None,
        rows: vec![Row {
            id: RowId::ChannelNotifications,
            title: strings::settings_channel_notifications().to_owned(),
            sub: Some(strings::settings_channel_notifications_sub().to_owned()),
            kind: Kind::Opens,
        }],
    });
    groups
}

/// The account's four switches as the server confirmed them, and the line
/// that says they follow the account; until its connection read them, they
/// say so instead of guessing.
fn switches(account: &AccountFacts) -> Vec<Row> {
    let switch = |id: RowId, title: &str, sub: Option<&str>, on: Option<bool>| Row {
        id,
        title: title.to_owned(),
        sub: sub.map(str::to_owned),
        kind: on.map_or_else(
            || Kind::Value(strings::settings_offline().to_owned()),
            Kind::Switch,
        ),
    };
    let known = account.notifications;
    let of = |pick: fn(&AccountNotifications) -> bool| known.as_ref().map(pick);
    vec![
        switch(
            RowId::MessageNotifications,
            strings::settings_message_notifications(),
            Some(strings::settings_message_notifications_sub()),
            of(|switches| switches.enabled),
        ),
        switch(
            RowId::NotifyMentions,
            strings::settings_notify_mentions(),
            None,
            of(|switches| switches.mentions),
        ),
        switch(
            RowId::ShowMessage,
            strings::settings_show_message(),
            Some(strings::settings_show_message_sub()),
            of(|switches| switches.message_preview),
        ),
        switch(
            RowId::NotificationSound,
            strings::settings_sound(),
            None,
            of(|switches| switches.sound),
        ),
        Row {
            id: RowId::FollowsAccount,
            title: strings::settings_follows_account(&account.server),
            sub: None,
            kind: Kind::Note,
        },
    ]
}

/// The device's Dock or taskbar badge.
#[cfg_attr(
    any(target_os = "macos", target_os = "windows"),
    expect(
        clippy::unnecessary_wraps,
        reason = "the badge row only exists on macOS and Windows"
    )
)]
fn dock_badge(cx: &Context<'_>) -> Option<Row> {
    #[cfg(any(target_os = "macos", target_os = "windows"))]
    {
        Some(Row {
            id: RowId::DockBadge,
            title: strings::settings_dock_badge().to_owned(),
            sub: None,
            kind: Kind::Choice(dock_badge_name(cx.general.dock_badge).to_owned()),
        })
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        let _ = cx;
        None
    }
}

/// A Dock badge choice's name, as its row and menu write it (macOS).
#[cfg(any(target_os = "macos", target_os = "windows"))]
pub(crate) fn dock_badge_name(choice: crate::dock_badge::DockBadge) -> &'static str {
    use crate::dock_badge::DockBadge;
    match choice {
        DockBadge::CountElseDot => strings::settings_dock_badge_count_else_dot(),
        DockBadge::CountOnly => strings::settings_dock_badge_count_only(),
        DockBadge::DotOnly => strings::settings_dock_badge_dot_only(),
        DockBadge::Off => strings::settings_dock_badge_off(),
    }
}
