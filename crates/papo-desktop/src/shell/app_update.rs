//! The shell's side of the update notice (`docs/design.md` §18): the checks that run while
//! Check for updates is on, Diagnostics' Check now, the download, the hand-off to the system's
//! installer and the ignored version. Every event goes through the notice's state machine
//! (`app_update`), and its effects are carried out here.
//!
//! Owns the checker and download tasks and their stopping; what is shown is `app_update`'s, the
//! release queries the SDK's (`papo_sdk::Updates`).

use papo_sdk::{
    AvailableUpdate, UPDATE_CHECK_INTERVAL, UPDATE_RETRY_INTERVAL, UpdateError, UpdateSource,
    Updates,
};
use rune::Tx;
use tokio_util::sync::CancellationToken;

use super::Shell;
use crate::app_update::{Effect, Event, UpdateNotice};
use crate::sdk_bridge::{Sdk, Updates as Posts};

/// The update notice and the tasks that feed it.
#[derive(Default)]
pub(crate) struct AppUpdate {
    pub(crate) notice: UpdateNotice,
    /// Stops the periodic checks; none while they don't run.
    checks: Option<CancellationToken>,
    /// The running download's number and what stops it; none while none runs.
    download: Option<(u64, CancellationToken)>,
}

impl Shell {
    /// Starts or stops the periodic checks as Check for updates says, in a build that checks.
    /// Turning it off quiets the notice.
    pub(super) fn follow_update_setting(&mut self, tx: &mut Tx) {
        let Some(source) = crate::app_update::source() else {
            return;
        };
        let wanted = self.general.settings().check_for_updates;
        match (wanted, self.app_update.checks.is_some()) {
            (true, false) => {
                if let Some(sdk) = self.sdk.as_ref() {
                    self.app_update.checks = Some(start_checks(sdk, source));
                }
            }
            (false, true) => {
                if let Some(checks) = self.app_update.checks.take() {
                    checks.cancel();
                }
                self.update_event(Event::TurnedOff, tx);
            }
            _ => {}
        }
    }

    /// Input that started outside the update panel closes it (`worked_outside`). Returns whether
    /// it changed.
    pub(super) fn update_worked_outside(&mut self) -> bool {
        if !self.app_update.notice.panel_open() {
            return false;
        }
        self.app_update.notice.step(Event::PanelClosed);
        true
    }

    /// Check now's state for the settings rows; none in a build that doesn't check.
    pub(crate) fn update_facts(&self) -> Option<crate::app_update::CheckNow> {
        crate::app_update::this_build_checks().then(|| self.app_update.notice.check_now())
    }

    /// The SDK opened: the checks start, when this build checks and the setting is on.
    pub(super) fn start_update_checks(&mut self, sdk: &Sdk<Shell>) {
        let Some(source) = crate::app_update::source() else {
            return;
        };
        if self.general.settings().check_for_updates && self.app_update.checks.is_none() {
            self.app_update.checks = Some(start_checks(sdk, source));
        }
    }

    /// Applies `event` to the notice and carries out what it asks. The keyboard follows the
    /// panel: into it when it opens, back to the pill when it closes with the pill still there.
    /// Returns true: the notice's views read what changed.
    pub(crate) fn update_event(&mut self, event: Event, tx: &mut Tx) -> bool {
        let was_open = self.app_update.notice.panel_open();
        for effect in self.app_update.notice.step(event) {
            self.update_effect(effect, tx);
        }
        let notice = &self.app_update.notice;
        if notice.panel_open() && !was_open {
            tx.focus(super::update_panel::UPDATE_PANEL_KEY, true);
        } else if was_open && !notice.panel_open() && notice.pill_shown() {
            tx.focus(super::update_panel::UPDATE_PILL_KEY, true);
        }
        true
    }

    fn update_effect(&mut self, effect: Effect, tx: &mut Tx) {
        match effect {
            Effect::Check => self.check_for_update_once(),
            Effect::Download { update, attempt } => self.download_update(*update, attempt),
            Effect::CancelDownload => {
                if let Some((_, stop)) = self.app_update.download.take() {
                    stop.cancel();
                }
            }
            Effect::OpenInstaller(file) => {
                if let Err(error) = tx.open_path(&file) {
                    log::warn!("the update was not handed to the installer: {error}");
                    self.update_event(Event::InstallerFailed, tx);
                }
            }
            Effect::Ignore(version) => {
                let mut next = self.general.settings().clone();
                next.ignored_update = Some(version);
                self.set_general(next, None, tx);
            }
        }
    }

    /// A check answered: the event it makes, with the version the person ignores.
    pub(super) fn update_checked(
        &mut self,
        answer: Result<Option<AvailableUpdate>, UpdateError>,
    ) -> Event {
        match answer {
            Ok(update) => Event::Checked {
                update: update.map(Box::new),
                ignored: self.general.settings().ignored_update.clone(),
            },
            Err(error) => {
                log::debug!("the update check failed: {error}");
                Event::CheckFailed
            }
        }
    }

    /// Check now: one check, apart from the periodic ones.
    fn check_for_update_once(&mut self) {
        let (Some(sdk), Some(source)) = (self.sdk.as_ref(), crate::app_update::source()) else {
            // Nothing can ask (the SDK isn't open): Check now says it failed, and can be pressed
            // again.
            self.app_update.notice.step(Event::CheckFailed);
            return;
        };
        let posts = sdk.updates();
        sdk.run(move |_client| async move {
            let answer = match Updates::new(source) {
                Ok(checker) => checker.latest().await,
                Err(error) => Err(error),
            };
            post_checked(&posts, answer, None);
        });
    }

    /// Downloads `update` as download number `attempt`, into a folder of its own inside the
    /// updates folder, which keeps only the newest download: a cancelled download's late writes
    /// land in its own folder, never in this one's.
    fn download_update(&mut self, update: AvailableUpdate, attempt: u64) {
        let (Some(sdk), Some(source), Some(updates)) = (
            self.sdk.as_ref(),
            crate::app_update::source(),
            crate::profile_dir::updates_dir(),
        ) else {
            log::warn!("the update was not downloaded: no folder or SDK to do it with");
            self.app_update
                .notice
                .step(Event::DownloadFailed { attempt });
            return;
        };
        let stop = CancellationToken::new();
        if let Some((_, older)) = self.app_update.download.replace((attempt, stop.clone())) {
            older.cancel();
        }
        let folder = updates.join(attempt.to_string());
        let posts = sdk.updates();
        sdk.run(move |_client| async move {
            // Older downloads, and any .part a quit left, go first. A missing folder is fine.
            let _ = tokio::task::spawn_blocking(move || std::fs::remove_dir_all(updates)).await;
            let progress = received_reporter(posts.clone(), attempt);
            let work = async {
                let checker = Updates::new(source)?;
                checker.download(&update, &folder, progress).await
            };
            let event = tokio::select! {
                () = stop.cancelled() => return,
                answer = work => match answer {
                    Ok(file) => Event::Downloaded { attempt, file },
                    Err(error) => {
                        log::warn!("the update did not download: {error}");
                        Event::DownloadFailed { attempt }
                    }
                },
            };
            posts.send_tx(move |shell, tx| {
                if shell
                    .app_update
                    .download
                    .as_ref()
                    .is_some_and(|(running, _)| *running == attempt)
                {
                    shell.app_update.download = None;
                }
                shell.update_event(event, tx)
            });
        });
    }
}

/// Runs the periodic checks on the SDK's runtime: one now, then every
/// [`UPDATE_CHECK_INTERVAL`], or [`UPDATE_RETRY_INTERVAL`] after a failure, until stopped.
fn start_checks(sdk: &Sdk<Shell>, source: UpdateSource) -> CancellationToken {
    let stop = CancellationToken::new();
    let stopped = stop.clone();
    sdk.watch(move |_client, posts| async move {
        let Ok(checker) = Updates::new(source) else {
            log::warn!("no update checks: the HTTP client could not be built");
            return;
        };
        loop {
            let answer = tokio::select! {
                () = stopped.cancelled() => return,
                answer = checker.latest() => answer,
            };
            let wait = if answer.is_ok() {
                UPDATE_CHECK_INTERVAL
            } else {
                UPDATE_RETRY_INTERVAL
            };
            post_checked(&posts, answer, Some(stopped.clone()));
            tokio::select! {
                () = stopped.cancelled() => return,
                () = tokio::time::sleep(wait) => {}
            }
        }
    });
    stop
}

/// Posts a check's answer. A periodic check's answer (`stopped` given) is dropped when the checks
/// stopped before it landed: Check for updates went off meanwhile.
fn post_checked(
    posts: &Posts<Shell>,
    answer: Result<Option<AvailableUpdate>, UpdateError>,
    stopped: Option<CancellationToken>,
) {
    posts.send_tx(move |shell, tx| {
        if stopped.is_some_and(|stopped| stopped.is_cancelled()) {
            return false;
        }
        let event = shell.update_checked(answer);
        shell.update_event(event, tx)
    });
}

/// Reports download `attempt`'s bytes received, once per new MiB so the view isn't redrawn for
/// every chunk.
fn received_reporter(posts: Posts<Shell>, attempt: u64) -> impl FnMut(u64) + Send {
    let mut last_mib = 0;
    move |bytes: u64| {
        let mib = bytes >> 20;
        if mib != last_mib {
            last_mib = mib;
            posts.send_tx(move |shell, tx| {
                shell.update_event(Event::Received { attempt, bytes }, tx)
            });
        }
    }
}
