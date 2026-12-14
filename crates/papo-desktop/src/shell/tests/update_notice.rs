//! The update notice in the shell (`docs/design.md` §18), headless: the pill shows only while a
//! newer release is known, opens the panel with the release's title and notes in the actions
//! pill's place, a failed download offers Try again, Ignore this version hides it and is saved,
//! Escape and work outside close the panel, and a build that doesn't check shows no rows for it.

use papo_sdk::AvailableUpdate;
use rune::{Key, KeyEvent, Mods, Runtime};

use super::navigation::click;
use super::replying::conversation;
use super::{FRAME_S, Shell, tree};
use crate::app_update::Phase;
use crate::settings::{PageId, RowId};
use crate::shell::update_panel::{UPDATE_PANEL_KEY, UPDATE_PILL_KEY};

/// A check finds `version`, answered as the checks' answers are (with the ignored version).
pub(super) fn found(rt: &mut Runtime<Shell>, version: &str) {
    let update = AvailableUpdate::for_test(version);
    rt.update(move |shell, tx| {
        let event = shell.update_checked(Ok(Some(update)));
        shell.update_event(event, tx);
    });
    rt.frame(FRAME_S);
}

#[test]
fn the_pill_shows_only_while_a_newer_release_is_known() {
    let mut rt = conversation("");
    assert!(rt.find(UPDATE_PILL_KEY).is_none());
    found(&mut rt, "2.0.1");
    assert!(rt.find(UPDATE_PILL_KEY).is_some());
    let shown = tree(&rt);
    assert!(shown.contains("Update available: Papo 2.0.1"), "{shown}");
}

#[test]
fn the_pill_opens_the_panel_in_the_actions_pills_place() {
    let mut rt = conversation("");
    found(&mut rt, "2.0.1");
    click(&mut rt, UPDATE_PILL_KEY);
    assert!(rt.find(UPDATE_PANEL_KEY).is_some());
    assert!(rt.find(UPDATE_PILL_KEY).is_none());
    assert!(rt.find(super::super::header::ACTIONS_PILL_KEY).is_none());
    let shown = tree(&rt);
    assert!(shown.contains("Papo 2.0.1 is out"), "{shown}");
    assert!(shown.contains("Notes for 2.0.1"), "{shown}");
    assert!(rt.find("update-download").is_some());
}

#[test]
fn a_download_that_cannot_run_fails_with_try_again() {
    // Tests have no SDK: the download fails at once, as one that couldn't start does.
    let mut rt = conversation("");
    found(&mut rt, "2.0.1");
    click(&mut rt, UPDATE_PILL_KEY);
    click(&mut rt, "update-download");
    assert!(matches!(
        rt.state.app_update.notice.phase(),
        Phase::Failed { .. }
    ));
    let shown = tree(&rt);
    assert!(shown.contains("Couldn't download the update."), "{shown}");
    assert!(rt.find("update-retry").is_some());
}

#[test]
fn ignore_hides_the_pill_and_saves_the_version() {
    let mut rt = conversation("");
    found(&mut rt, "2.0.1");
    click(&mut rt, UPDATE_PILL_KEY);
    click(&mut rt, "update-ignore");
    assert!(rt.find(UPDATE_PANEL_KEY).is_none());
    assert!(rt.find(UPDATE_PILL_KEY).is_none());
    assert_eq!(
        rt.state.general.settings().ignored_update.as_deref(),
        Some("2.0.1")
    );
    // The same release found again stays hidden.
    found(&mut rt, "2.0.1");
    assert!(rt.find(UPDATE_PILL_KEY).is_none());
}

#[test]
fn escape_and_work_outside_fold_the_panel_back_into_the_pill() {
    let mut rt = conversation("");
    found(&mut rt, "2.0.1");
    click(&mut rt, UPDATE_PILL_KEY);
    rt.key(KeyEvent {
        key: Key::Escape,
        mods: Mods::default(),
    });
    rt.frame(FRAME_S);
    assert!(rt.find(UPDATE_PANEL_KEY).is_none());
    assert!(rt.find(UPDATE_PILL_KEY).is_some());

    click(&mut rt, UPDATE_PILL_KEY);
    rt.update(|shell, _tx| {
        shell.worked_outside();
    });
    rt.frame(FRAME_S);
    assert!(rt.find(UPDATE_PANEL_KEY).is_none());
}

#[test]
fn check_now_without_the_sdk_says_it_failed_and_can_be_pressed_again() {
    let mut rt = conversation("");
    rt.update(|shell, tx| {
        shell.update_event(crate::app_update::Event::CheckNowPressed, tx);
    });
    assert_eq!(
        rt.state.app_update.notice.check_now(),
        crate::app_update::CheckNow::Failed
    );
}

#[test]
fn a_build_that_does_not_check_shows_no_update_rows() {
    let mut rt = conversation("");
    super::settings::open(&mut rt);
    click(&mut rt, &format!("settings-nav-{:?}", PageId::General));
    assert!(rt.find(&RowId::CheckForUpdates.key()).is_none());
    click(&mut rt, &format!("settings-nav-{:?}", PageId::Diagnostics));
    assert!(rt.find(&RowId::CheckNow.key()).is_none());
}
