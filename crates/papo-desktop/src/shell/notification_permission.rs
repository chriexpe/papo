//! Whether the system lets Papo show notifications, for the line under Settings ›
//! Notifications on Windows and macOS. Refresh when settings opens and when
//! focus returns from the system settings page.
//!
//! Owns the last answer, asking for it and opening the system's page; the rows are
//! `settings`'.

use super::Shell;

/// Whether this platform shows the line.
const SHOWN: bool = cfg!(any(target_os = "macos", target_os = "windows"));

/// The last answer the system gave.
#[derive(Default)]
pub(crate) struct NotificationPermission {
    refused: bool,
}

impl Shell {
    /// Asks the system again, off the UI thread; the line follows the answer.
    pub(crate) fn read_notification_permission(&mut self) {
        if !SHOWN {
            return;
        }
        let Some(sdk) = &self.sdk else {
            return;
        };
        let updates = sdk.updates();
        sdk.run(move |_client| async move {
            let (send, answer) = tokio::sync::oneshot::channel();
            rune_notify::permission(move |permission| {
                let _ = send.send(permission);
            });
            if let Ok(permission) = answer.await {
                updates.send(move |shell| shell.notification_permission_read(permission));
            }
        });
    }

    /// The system's answer. Returns whether the line came or went.
    pub(super) fn notification_permission_read(
        &mut self,
        permission: rune_notify::Permission,
    ) -> bool {
        let refused = permission == rune_notify::Permission::Denied;
        let changed = self.notification_permission.refused != refused;
        self.notification_permission.refused = refused;
        changed
    }

    /// Whether the system refused Papo's notifications, as it last said.
    pub(crate) fn notifications_refused(&self) -> bool {
        self.notification_permission.refused
    }

    /// Open System Settings: the system's notification settings for Papo, off the UI
    /// thread (handing off to the system can block briefly).
    pub(crate) fn open_notification_settings(&self) {
        let Some(sdk) = &self.sdk else {
            return;
        };
        sdk.run(|_client| async move {
            match tokio::task::spawn_blocking(rune_notify::open_settings).await {
                Ok(Ok(())) => {}
                Ok(Err(error)) => log::warn!("the notification settings did not open: {error}"),
                Err(error) => log::warn!("the notification settings did not open: {error}"),
            }
        });
    }
}
