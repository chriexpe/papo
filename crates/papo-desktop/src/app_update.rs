//! The update notice (`docs/design.md` §18): whether this build checks GitHub for updates, and
//! one state machine for what the notice shows (the header's pill, its panel and Diagnostics'
//! Check now): a newer release known, its download, the checked file, the hand-off to the
//! installer, a failure.
//!
//! Owns the notice's state and the rules between its states. Finding and downloading releases is
//! the SDK's (`papo_sdk::Updates`); running them, the switch and the ignored version are the
//! shell's (`shell::app_update`); drawing is the views'.

use std::path::PathBuf;

use papo_sdk::{AvailableUpdate, UpdateSource};
use rune::machine::Effects;

/// The repository whose releases carry this app.
const REPOSITORY: &str = "chriexpe/papo-frontend";
/// The end of the release file this build installs from (`release.yml` names it).
#[cfg(not(any(target_os = "windows", target_os = "macos")))]
const FILE_SUFFIX: &str = "-linux-x86_64.flatpak";
#[cfg(target_os = "macos")]
const FILE_SUFFIX: &str = "-macos-universal.dmg";
#[cfg(target_os = "windows")]
const FILE_SUFFIX: &str = "-windows-x86_64.exe";

/// Where this build's updates come from: only packages a GitHub release attaches, which the release
/// CI builds with `PAPO_UPDATES_FROM=github`. Other builds (the AUR's, development builds) have
/// none, and show nothing of the notice.
pub(crate) fn source() -> Option<UpdateSource> {
    if !this_build_checks() {
        return None;
    }
    UpdateSource::new(REPOSITORY, FILE_SUFFIX, env!("CARGO_PKG_VERSION")).ok()
}

/// Whether this is the build a release attaches, which checks for updates ([`source`]).
pub(crate) fn this_build_checks() -> bool {
    option_env!("PAPO_UPDATES_FROM") == Some("github")
}

/// Where the notice is.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Phase {
    /// No newer release is known, or the person ignored it: no pill.
    Quiet,
    /// A newer release is known.
    Available(AvailableUpdate),
    /// Its file is downloading, as download number `attempt`; `received_bytes` so far.
    Downloading {
        update: AvailableUpdate,
        attempt: u64,
        received_bytes: u64,
    },
    /// Its file is downloaded and matches the release's checksum.
    Checked {
        update: AvailableUpdate,
        file: PathBuf,
    },
    /// The file went to the system's installer; the person finishes there.
    Handed {
        update: AvailableUpdate,
        file: PathBuf,
    },
    /// The download failed, or its file didn't match; Try again downloads it again.
    Failed { update: AvailableUpdate },
}

impl Phase {
    /// The release this phase is about.
    pub(crate) fn update(&self) -> Option<&AvailableUpdate> {
        match self {
            Phase::Quiet => None,
            Phase::Available(update)
            | Phase::Downloading { update, .. }
            | Phase::Checked { update, .. }
            | Phase::Handed { update, .. }
            | Phase::Failed { update } => Some(update),
        }
    }
}

/// Diagnostics' Check now.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum CheckNow {
    /// Not asked, or its answer was to open the panel.
    Idle,
    Checking,
    /// "You have the newest Papo".
    Newest,
    Failed,
}

/// What happens to the notice.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Event {
    /// A check answered: the newest release for this build, if any, and the version the person
    /// ignores, if any.
    Checked {
        update: Option<Box<AvailableUpdate>>,
        ignored: Option<String>,
    },
    /// A check failed; what is known stays.
    CheckFailed,
    CheckNowPressed,
    PillPressed,
    /// Escape, ✕ or a press outside.
    PanelClosed,
    /// Download, or Try again after a failure.
    DownloadPressed,
    /// Download number `attempt` received `bytes` so far. A result of any other download (one
    /// cancelled, or superseded) is dropped.
    Received {
        attempt: u64,
        bytes: u64,
    },
    Downloaded {
        attempt: u64,
        file: PathBuf,
    },
    DownloadFailed {
        attempt: u64,
    },
    CancelPressed,
    OpenInstallerPressed,
    /// The system couldn't open the installer: Open installer is offered again.
    InstallerFailed,
    IgnorePressed,
    /// Check for updates was turned off.
    TurnedOff,
}

/// What the shell does for the notice.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Effect {
    /// Check once now.
    Check,
    /// Download the update's file, as download number `attempt`.
    Download {
        update: Box<AvailableUpdate>,
        attempt: u64,
    },
    CancelDownload,
    /// Hand this file to the system's installer.
    OpenInstaller(PathBuf),
    /// Remember that this version is ignored.
    Ignore(String),
}

/// The notice.
#[derive(Debug)]
pub(crate) struct UpdateNotice {
    phase: Phase,
    panel_open: bool,
    check_now: CheckNow,
    /// The number the last download was given; each download takes the next.
    attempts: u64,
}

impl Default for UpdateNotice {
    fn default() -> UpdateNotice {
        UpdateNotice {
            phase: Phase::Quiet,
            panel_open: false,
            check_now: CheckNow::Idle,
            attempts: 0,
        }
    }
}

impl UpdateNotice {
    pub(crate) fn phase(&self) -> &Phase {
        &self.phase
    }

    /// Whether the header shows the pill.
    pub(crate) fn pill_shown(&self) -> bool {
        self.phase != Phase::Quiet
    }

    /// Whether the panel is open (it shows only with the pill).
    pub(crate) fn panel_open(&self) -> bool {
        self.panel_open && self.pill_shown()
    }

    pub(crate) fn check_now(&self) -> CheckNow {
        self.check_now
    }

    /// Applies `event`; returns what the shell must do.
    pub(crate) fn step(&mut self, event: Event) -> Effects<Effect> {
        match event {
            Event::Checked { update, ignored } => {
                let update = update
                    .map(|update| *update)
                    .filter(|update| ignored.as_ref() != Some(&update.version));
                self.checked(update);
                Effects::none()
            }
            Event::CheckFailed => {
                if self.check_now == CheckNow::Checking {
                    self.check_now = CheckNow::Failed;
                }
                Effects::none()
            }
            Event::CheckNowPressed => {
                if self.check_now == CheckNow::Checking {
                    return Effects::none();
                }
                self.check_now = CheckNow::Checking;
                Effects::one(Effect::Check)
            }
            Event::PillPressed => {
                self.panel_open = self.pill_shown();
                Effects::none()
            }
            Event::PanelClosed => {
                self.panel_open = false;
                Effects::none()
            }
            Event::DownloadPressed => self.download(),
            Event::Received { attempt, bytes } => {
                if let Phase::Downloading {
                    attempt: current,
                    received_bytes,
                    ..
                } = &mut self.phase
                    && *current == attempt
                {
                    *received_bytes = bytes;
                }
                Effects::none()
            }
            Event::Downloaded { attempt, file } => {
                if let Some(update) = self.downloading(attempt) {
                    self.phase = Phase::Checked { update, file };
                }
                Effects::none()
            }
            Event::DownloadFailed { attempt } => {
                if let Some(update) = self.downloading(attempt) {
                    self.phase = Phase::Failed { update };
                }
                Effects::none()
            }
            Event::CancelPressed => {
                let Phase::Downloading { update, .. } = &self.phase else {
                    return Effects::none();
                };
                self.phase = Phase::Available(update.clone());
                Effects::one(Effect::CancelDownload)
            }
            Event::OpenInstallerPressed => {
                let Phase::Checked { update, file } = &self.phase else {
                    return Effects::none();
                };
                let file = file.clone();
                self.phase = Phase::Handed {
                    update: update.clone(),
                    file: file.clone(),
                };
                Effects::one(Effect::OpenInstaller(file))
            }
            Event::InstallerFailed => {
                if let Phase::Handed { update, file } = &self.phase {
                    self.phase = Phase::Checked {
                        update: update.clone(),
                        file: file.clone(),
                    };
                }
                Effects::none()
            }
            Event::IgnorePressed => self.ignore(),
            Event::TurnedOff => {
                self.check_now = CheckNow::Idle;
                self.quiet()
            }
        }
    }

    /// A check's answer. An update on its way (downloading, or downloaded and checked) is kept; a
    /// newer release replaces anything else (a hand-off may have been abandoned), and none quiets
    /// a notice that only showed one.
    fn checked(&mut self, update: Option<AvailableUpdate>) {
        let answered_check_now = self.check_now == CheckNow::Checking;
        match update {
            None => {
                if matches!(self.phase, Phase::Available(_)) {
                    self.phase = Phase::Quiet;
                }
                if answered_check_now {
                    self.check_now = CheckNow::Newest;
                }
            }
            Some(update) => {
                let under_way = matches!(
                    self.phase,
                    Phase::Downloading { .. } | Phase::Checked { .. }
                );
                let same = self.phase.update() == Some(&update);
                if !under_way && !same {
                    self.phase = Phase::Available(update);
                }
                if answered_check_now {
                    self.check_now = CheckNow::Idle;
                    self.panel_open = true;
                }
            }
        }
    }

    fn download(&mut self) -> Effects<Effect> {
        let update = match &self.phase {
            Phase::Available(update) | Phase::Failed { update } => update.clone(),
            _ => return Effects::none(),
        };
        self.attempts += 1;
        self.phase = Phase::Downloading {
            update: update.clone(),
            attempt: self.attempts,
            received_bytes: 0,
        };
        Effects::one(Effect::Download {
            update: Box::new(update),
            attempt: self.attempts,
        })
    }

    /// The update download number `attempt` is for, while it is the one under way.
    fn downloading(&self, attempt: u64) -> Option<AvailableUpdate> {
        match &self.phase {
            Phase::Downloading {
                update,
                attempt: current,
                ..
            } if *current == attempt => Some(update.clone()),
            _ => None,
        }
    }

    fn ignore(&mut self) -> Effects<Effect> {
        let version = match &self.phase {
            Phase::Available(update)
            | Phase::Failed { update }
            | Phase::Checked { update, .. }
            | Phase::Handed { update, .. } => update.version.clone(),
            Phase::Quiet | Phase::Downloading { .. } => return Effects::none(),
        };
        self.phase = Phase::Quiet;
        self.panel_open = false;
        Effects::one(Effect::Ignore(version))
    }

    /// Quiets the notice; a download on its way is cancelled.
    fn quiet(&mut self) -> Effects<Effect> {
        let downloading = matches!(self.phase, Phase::Downloading { .. });
        self.phase = Phase::Quiet;
        self.panel_open = false;
        if downloading {
            Effects::one(Effect::CancelDownload)
        } else {
            Effects::none()
        }
    }
}

#[cfg(test)]
mod tests;
