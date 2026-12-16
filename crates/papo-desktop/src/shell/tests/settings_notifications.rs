//! Settings › Notifications (`docs/design.md` §8): the account's four
//! switches as the server confirmed them (and none guessed before), the line
//! that says they follow the account, and Channel notifications opening the
//! server card; and Conversations' Mention when replying, the account's too.

use rune::Runtime;

use super::navigation::{ana, click, entry, named};
use super::settings::open;
use super::*;
use crate::badges::Badge;
use crate::live_watch::Posted;
use crate::server_card::GROWN_CARD_KEY;
use crate::server_list::ServerList;
use crate::settings::{PageId, RowId};

/// The app with Lumen's account signed in and Settings › Notifications
/// open.
fn notifications_page() -> Runtime<Shell> {
    account_page(PageId::Notifications)
}

/// The app with Lumen's account signed in and Settings › `page` open.
fn account_page(page: PageId) -> Runtime<Shell> {
    let mut rt = app();
    let lumen = entry("Lumen", &["general"]);
    rt.update(move |shell, tx| {
        shell.servers_changed(
            ServerList {
                servers: vec![lumen],
                direct: Badge::default(),
                account_badges: std::collections::BTreeMap::new(),
            },
            tx,
        );
        shell.nav.select_server(named("Lumen"));
    });
    rt.frame(FRAME_S);
    open(&mut rt);
    click(&mut rt, &format!("settings-nav-{page:?}"));
    rt
}

fn confirm(rt: &mut Runtime<Shell>, switches: Option<papo_sdk::AccountNotifications>) {
    rt.update(move |shell, tx| {
        shell.activity_posted(ana("Lumen").id, Posted::Notifications(switches), tx);
    });
    rt.frame(FRAME_S);
}

#[test]
fn before_the_server_confirms_them_the_switches_say_not_connected() {
    let rt = notifications_page();
    let tree = tree(&rt);
    assert!(tree.contains("Message notifications"), "{tree}");
    assert!(tree.contains("Not connected"), "{tree}");
    let json = rt.accessibility_json();
    for row in [
        RowId::MessageNotifications,
        RowId::NotifyMentions,
        RowId::ShowMessage,
        RowId::NotificationSound,
    ] {
        assert_eq!(
            checked(&json, &row.key()),
            None,
            "{row:?} is no switch until the server confirms its value"
        );
    }
    assert!(
        tree.contains("These follow your account on Lumen."),
        "{tree}"
    );
}

#[test]
fn the_switches_show_what_the_server_confirmed() {
    let mut rt = notifications_page();
    confirm(
        &mut rt,
        Some(papo_sdk::AccountNotifications {
            enabled: true,
            mentions: true,
            message_preview: false,
            sound: true,
            notify_reply: true,
        }),
    );
    let tree = rt.accessibility_json();
    assert_eq!(
        checked(&tree, &RowId::MessageNotifications.key()),
        Some(true)
    );
    assert_eq!(checked(&tree, &RowId::ShowMessage.key()), Some(false));
}

#[test]
fn mention_when_replying_shows_the_accounts_choice_and_starts_its_replies() {
    let mut rt = account_page(PageId::Conversations);
    let tree = tree(&rt);
    assert!(tree.contains("Mention when replying"), "{tree}");
    assert!(
        tree.contains("New replies start with @ on. Follows your account on Lumen."),
        "{tree}"
    );
    let key = RowId::MentionWhenReplying.key();
    assert_eq!(checked(&rt.accessibility_json(), &key), None);
    confirm(
        &mut rt,
        Some(papo_sdk::AccountNotifications {
            enabled: true,
            mentions: true,
            message_preview: true,
            sound: true,
            notify_reply: false,
        }),
    );
    assert_eq!(checked(&rt.accessibility_json(), &key), Some(false));
    assert!(!rt.state.mention_when_replying(ana("Lumen").id));
    // A flip saves the account's setting, through the same call as the Notifications switches.
    assert_eq!(
        Shell::notification_switch(RowId::MentionWhenReplying, true),
        Some(papo_sdk::operations::settings::NotificationSwitch::NotifyReply(true))
    );
}

/// Whether the switch keyed `key` reads as checked in the accessibility
/// tree; none when no such node, or it is no switch.
fn checked(node: &serde_json::Value, key: &str) -> Option<bool> {
    if node["key"] == key {
        if node["role"] != "switch" {
            return None;
        }
        let states = node["states"].as_array();
        return Some(states.is_some_and(|states| states.iter().any(|state| state == "checked")));
    }
    node["children"]
        .as_array()?
        .iter()
        .find_map(|child| checked(child, key))
}

#[test]
fn channel_notifications_closes_the_panel_and_opens_the_server_card() {
    let mut rt = notifications_page();
    click(&mut rt, &RowId::ChannelNotifications.key());
    assert!(rt.state.settings().is_none());
    assert!(rt.find(GROWN_CARD_KEY).is_some(), "{}", tree(&rt));
}

#[test]
fn a_refusal_by_the_system_shows_its_line_with_open_system_settings_until_allowed() {
    let mut rt = notifications_page();
    let before = tree(&rt);
    assert!(
        !before.contains("Notifications are off for Papo"),
        "{before}"
    );
    rt.update(|shell, _tx| {
        assert!(shell.notification_permission_read(rune_notify::Permission::Denied));
    });
    rt.frame(FRAME_S);
    let refused = tree(&rt);
    assert!(
        refused.contains(if cfg!(target_os = "windows") {
            "Notifications are off for Papo in Windows."
        } else {
            "Notifications are off for Papo in macOS."
        }),
        "{refused}"
    );
    assert!(rt.find(&RowId::OpenNotificationSettings.key()).is_some());
    rt.update(|shell, _tx| {
        assert!(shell.notification_permission_read(rune_notify::Permission::Allowed));
    });
    rt.frame(FRAME_S);
    assert!(!tree(&rt).contains("Notifications are off for Papo"));
    assert!(rt.find(&RowId::OpenNotificationSettings.key()).is_none());
}

#[cfg(any(target_os = "macos", target_os = "windows"))]
#[test]
fn the_app_badge_shows_its_choice_and_a_pick_saves_it() {
    use crate::dock_badge::DockBadge;
    use crate::shell::SettingChoice;
    let mut rt = notifications_page();
    let shown = tree(&rt);
    assert!(
        shown.contains(if cfg!(target_os = "windows") {
            "Taskbar badge"
        } else {
            "Dock badge"
        }),
        "{shown}"
    );
    assert!(shown.contains("Count, else dot"), "the default: {shown}");
    rt.update(|shell, tx| {
        shell.settings_chosen(SettingChoice::DockBadge(DockBadge::DotOnly), tx);
    });
    rt.frame(FRAME_S);
    assert_eq!(rt.state.general.settings().dock_badge, DockBadge::DotOnly);
    let shown = tree(&rt);
    assert!(shown.contains("Dot only"), "{shown}");
}
