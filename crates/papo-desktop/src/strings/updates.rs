//! The update notice's strings (`docs/design.md` §18): the header's pill, its panel, General's
//! Updates group and Diagnostics' Check now. The catalog entries are `update.*` and
//! `settings.*`.

use super::{I18N, Key, catalog};

/// The pill's label: "Update".
pub(crate) fn update_pill() -> &'static str {
    text!("update.pill")
}

/// The pill's spoken label: "Update available: Papo 2.0.1".
pub(crate) fn update_pill_label(version: &str) -> String {
    template!("update.pill_label", "version" => version)
}

/// The panel's header: "Papo 2.0.1 is out".
pub(crate) fn update_title(version: &str) -> String {
    template!("update.title", "version" => version)
}

/// ✕'s label.
pub(crate) fn update_close() -> &'static str {
    text!("update.close")
}

/// Over the release notes.
pub(crate) fn update_whats_new() -> &'static str {
    text!("update.whats_new")
}

pub(crate) fn update_download() -> &'static str {
    text!("update.download")
}

pub(crate) fn update_ignore() -> &'static str {
    text!("update.ignore")
}

/// The download's progress: "41.2 of 70 MB".
pub(crate) fn update_progress(received_bytes: u64, total_bytes: u64) -> String {
    let (done, total) = super::size_pair(received_bytes, total_bytes);
    template!("update.progress", "done" => &done, "total" => &total)
}

pub(crate) fn update_cancel() -> &'static str {
    text!("update.cancel")
}

/// The file is downloaded and matches its checksum.
pub(crate) fn update_checked() -> &'static str {
    text!("update.checked")
}

pub(crate) fn update_open_installer() -> &'static str {
    text!("update.open_installer")
}

/// After the file went to the installer.
pub(crate) fn update_after() -> &'static str {
    if cfg!(target_os = "macos") {
        text!("update.after_mac")
    } else {
        text!("update.after")
    }
}

pub(crate) fn update_failed() -> &'static str {
    text!("update.failed")
}

pub(crate) fn update_retry() -> &'static str {
    text!("update.retry")
}

/// General's Updates group.
pub(crate) fn settings_group_updates() -> &'static str {
    text!("settings.group_updates")
}

pub(crate) fn settings_check_for_updates() -> &'static str {
    text!("settings.check_for_updates")
}

pub(crate) fn settings_check_for_updates_summary() -> &'static str {
    text!("settings.check_for_updates_summary")
}

/// Diagnostics' Check now.
pub(crate) fn settings_check_now() -> &'static str {
    text!("settings.check_now")
}

/// Check now's answer while it waits.
pub(crate) fn settings_check_now_checking() -> &'static str {
    text!("settings.check_now_checking")
}

/// Check now's answer when there is nothing newer.
pub(crate) fn settings_check_now_newest() -> &'static str {
    text!("settings.check_now_newest")
}

/// Check now's answer when GitHub couldn't be asked.
pub(crate) fn settings_check_now_failed() -> &'static str {
    text!("settings.check_now_failed")
}
