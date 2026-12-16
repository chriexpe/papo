//! Versioned backend account notification policy, from `whoami` and the `user_settings_update`
//! the backend sends the account's connections; device overrides remain in FULL state.sqlite.
use super::AccountNotifications;
use crate::{ClientError, Generation, session::SessionInner};
use papo_api::wire::{Notifications, UserSettings, WhoamiResponseSettings};

pub(crate) struct BackendPolicy {
    pub generation: Generation,
    version: i64,
    pub config: Notifications,
}
pub(crate) fn remember(
    session: &SessionInner,
    generation: Generation,
    settings: Option<WhoamiResponseSettings>,
) -> Result<(), ClientError> {
    let version = settings
        .as_ref()
        .and_then(|settings| settings.version)
        .unwrap_or(0);
    let account = settings
        .and_then(|settings| settings.config)
        .unwrap_or_default();
    // Unstated (a server before the setting) is on, as the backend's default.
    let notify_reply = account.notify_reply != Some(false);
    let config = account.notifications.unwrap_or_default();
    session.epochs.apply(generation, || {
        let mut cached = session
            .notifications
            .backend
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        if cached
            .as_ref()
            .is_none_or(|current| current.generation != generation || version >= current.version)
        {
            let changed = cached.as_ref().is_none_or(|current| {
                current.generation != generation
                    || effective_config(&current.config) != effective_config(&config)
            });
            let confirmed = switches(&config, notify_reply);
            *cached = Some(BackendPolicy {
                generation,
                version,
                config,
            });
            drop(cached);
            session.notifications.account.send_if_modified(|current| {
                let changed = *current != Some(confirmed);
                *current = Some(confirmed);
                changed
            });
            if changed {
                session.notifications.policy_changes.send_replace(());
            }
        }
    })?;
    Ok(())
}

/// Adopts the settings the backend announced after a save on any of the account's
/// connections, as a `whoami` read would.
/// # Errors
/// `Superseded` when `generation` is no longer current.
pub(crate) fn announced(
    session: &SessionInner,
    generation: Generation,
    settings: &UserSettings,
) -> Result<(), ClientError> {
    remember(
        session,
        generation,
        Some(WhoamiResponseSettings {
            version: settings.version,
            config: settings.config.clone(),
        }),
    )
}

/// What the delivery policy reads; the reply default changes only what the account sends.
fn effective_config(config: &Notifications) -> [bool; 4] {
    let AccountNotifications {
        enabled,
        mentions,
        message_preview,
        sound,
        ..
    } = switches(config, true);
    [enabled, mentions, message_preview, sound]
}

/// The switches as the delivery policy reads them: unstated is on.
fn switches(config: &Notifications, notify_reply: bool) -> AccountNotifications {
    AccountNotifications {
        enabled: config.enabled != Some(false),
        mentions: config.mentions != Some(false),
        message_preview: config.message_preview != Some(false),
        sound: config.sound != Some(false),
        notify_reply,
    }
}
