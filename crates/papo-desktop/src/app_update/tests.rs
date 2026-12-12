use std::path::PathBuf;

use papo_sdk::AvailableUpdate;

use super::{CheckNow, Effect, Event, Phase, UpdateNotice};

fn release(version: &str) -> AvailableUpdate {
    AvailableUpdate::for_test(version)
}

fn found(version: &str) -> Event {
    Event::Checked {
        update: Some(Box::new(release(version))),
        ignored: None,
    }
}

fn effects(notice: &mut UpdateNotice, event: Event) -> Vec<Effect> {
    notice.step(event).into_iter().collect()
}

#[test]
fn a_newer_release_shows_the_pill_and_none_keeps_it_hidden() {
    let mut notice = UpdateNotice::default();
    notice.step(Event::Checked {
        update: None,
        ignored: None,
    });
    assert!(!notice.pill_shown());
    notice.step(found("2.0.1"));
    assert!(notice.pill_shown());
    assert_eq!(notice.phase(), &Phase::Available(release("2.0.1")));
}

#[test]
fn an_ignored_version_shows_nothing_and_a_newer_one_does() {
    let mut notice = UpdateNotice::default();
    notice.step(Event::Checked {
        update: Some(Box::new(release("2.0.1"))),
        ignored: Some("2.0.1".to_owned()),
    });
    assert!(!notice.pill_shown());
    notice.step(Event::Checked {
        update: Some(Box::new(release("2.0.2"))),
        ignored: Some("2.0.1".to_owned()),
    });
    assert!(notice.pill_shown());
}

#[test]
fn a_failed_check_never_hides_what_is_known() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::CheckFailed);
    assert_eq!(notice.phase(), &Phase::Available(release("2.0.1")));
}

#[test]
fn download_checks_and_hands_the_file_to_the_installer() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    assert_eq!(
        effects(&mut notice, Event::DownloadPressed),
        [Effect::Download {
            update: Box::new(release("2.0.1")),
            attempt: 1
        }]
    );
    notice.step(Event::Received {
        attempt: 1,
        bytes: 1024,
    });
    assert!(matches!(
        notice.phase(),
        Phase::Downloading {
            attempt: 1,
            received_bytes: 1024,
            ..
        }
    ));
    let file = PathBuf::from("/cache/updates/Papo-2.0.1-linux-x86_64.flatpak");
    notice.step(Event::Downloaded {
        attempt: 1,
        file: file.clone(),
    });
    assert_eq!(
        effects(&mut notice, Event::OpenInstallerPressed),
        [Effect::OpenInstaller(file.clone())]
    );
    assert_eq!(
        notice.phase(),
        &Phase::Handed {
            update: release("2.0.1"),
            file,
        }
    );
}

#[test]
fn a_failed_hand_off_offers_open_installer_again() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::DownloadPressed);
    let file = PathBuf::from("/cache/updates/1/Papo-2.0.1-linux-x86_64.flatpak");
    notice.step(Event::Downloaded {
        attempt: 1,
        file: file.clone(),
    });
    notice.step(Event::OpenInstallerPressed);
    notice.step(Event::InstallerFailed);
    assert_eq!(
        notice.phase(),
        &Phase::Checked {
            update: release("2.0.1"),
            file,
        }
    );
}

#[test]
fn a_cancelled_downloads_late_result_is_dropped() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::DownloadPressed);
    notice.step(Event::CancelPressed);
    notice.step(Event::DownloadPressed);
    // Download 1 finished just before it was cancelled; its answer lands late.
    notice.step(Event::Downloaded {
        attempt: 1,
        file: PathBuf::from("/cache/updates/1/old"),
    });
    notice.step(Event::DownloadFailed { attempt: 1 });
    notice.step(Event::Received {
        attempt: 1,
        bytes: 9,
    });
    assert!(matches!(
        notice.phase(),
        Phase::Downloading {
            attempt: 2,
            received_bytes: 0,
            ..
        }
    ));
}

#[test]
fn a_newer_release_replaces_a_hand_off_but_not_a_checked_file() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::DownloadPressed);
    notice.step(Event::Downloaded {
        attempt: 1,
        file: PathBuf::from("/f"),
    });
    notice.step(found("2.0.2"));
    assert!(matches!(notice.phase(), Phase::Checked { .. }));
    notice.step(Event::OpenInstallerPressed);
    notice.step(found("2.0.1"));
    assert!(matches!(notice.phase(), Phase::Handed { .. }));
    notice.step(found("2.0.2"));
    assert_eq!(notice.phase(), &Phase::Available(release("2.0.2")));
}

#[test]
fn a_failed_download_offers_try_again() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::DownloadPressed);
    notice.step(Event::DownloadFailed { attempt: 1 });
    assert_eq!(
        notice.phase(),
        &Phase::Failed {
            update: release("2.0.1")
        }
    );
    assert_eq!(
        effects(&mut notice, Event::DownloadPressed),
        [Effect::Download {
            update: Box::new(release("2.0.1")),
            attempt: 2
        }]
    );
}

#[test]
fn cancel_stops_the_download_and_offers_it_again() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::DownloadPressed);
    assert_eq!(
        effects(&mut notice, Event::CancelPressed),
        [Effect::CancelDownload]
    );
    assert_eq!(notice.phase(), &Phase::Available(release("2.0.1")));
}

#[test]
fn a_check_during_a_download_leaves_it_alone() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::DownloadPressed);
    notice.step(found("2.0.2"));
    notice.step(Event::Checked {
        update: None,
        ignored: None,
    });
    assert!(
        matches!(notice.phase(), Phase::Downloading { update, .. } if update.version == "2.0.1")
    );
}

#[test]
fn ignore_hides_the_pill_closes_the_panel_and_is_remembered() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::PillPressed);
    assert!(notice.panel_open());
    assert_eq!(
        effects(&mut notice, Event::IgnorePressed),
        [Effect::Ignore("2.0.1".to_owned())]
    );
    assert!(!notice.pill_shown());
    assert!(!notice.panel_open());
}

#[test]
fn check_now_answers_newest_or_opens_the_panel() {
    let mut notice = UpdateNotice::default();
    assert_eq!(
        effects(&mut notice, Event::CheckNowPressed),
        [Effect::Check]
    );
    assert_eq!(effects(&mut notice, Event::CheckNowPressed), []);
    notice.step(Event::Checked {
        update: None,
        ignored: None,
    });
    assert_eq!(notice.check_now(), CheckNow::Newest);

    notice.step(Event::CheckNowPressed);
    notice.step(found("2.0.1"));
    assert_eq!(notice.check_now(), CheckNow::Idle);
    assert!(notice.panel_open());

    notice.step(Event::CheckNowPressed);
    notice.step(Event::CheckFailed);
    assert_eq!(notice.check_now(), CheckNow::Failed);
}

#[test]
fn turning_checks_off_quiets_the_notice_and_cancels_a_download() {
    let mut notice = UpdateNotice::default();
    notice.step(found("2.0.1"));
    notice.step(Event::DownloadPressed);
    assert_eq!(
        effects(&mut notice, Event::TurnedOff),
        [Effect::CancelDownload]
    );
    assert!(!notice.pill_shown());
}

#[test]
fn the_panel_opens_only_with_the_pill() {
    let mut notice = UpdateNotice::default();
    notice.step(Event::PillPressed);
    assert!(!notice.panel_open());
    notice.step(found("2.0.1"));
    notice.step(Event::PillPressed);
    assert!(notice.panel_open());
    notice.step(Event::PanelClosed);
    assert!(!notice.panel_open());
}

#[test]
fn development_builds_check_nothing() {
    // Tests are never built with the release CI's marker.
    assert!(super::source().is_none());
}
