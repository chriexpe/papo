//! Background quality (papo-compose-design §7.7, shared with Android): its menu, Light,
//! Automatic and Full, the current one ticked, and the choice handed to the SDK, which keeps it
//! and runs the camera's processing at it.

use crate::menu::{MenuAction, MenuItem};
use crate::settings::RowId;
use crate::shell::{SettingChoice, Shell};
use crate::strings;
use papo_sdk::{CameraEffectQuality, ClientError};

/// The choices, lightest first.
const QUALITIES: [CameraEffectQuality; 3] = [
    CameraEffectQuality::Light,
    CameraEffectQuality::Auto,
    CameraEffectQuality::Full,
];

/// A quality's name, as its row and menu say it.
pub(crate) fn quality_name(quality: CameraEffectQuality) -> &'static str {
    match quality {
        CameraEffectQuality::Light => strings::camera_quality_light(),
        CameraEffectQuality::Full => strings::camera_quality_full(),
        _ => strings::camera_quality_auto(),
    }
}

impl Shell {
    /// Background quality's menu; `None` for any other row.
    pub(crate) fn camera_quality_items(&self, row: RowId) -> Option<Vec<MenuItem>> {
        if row != RowId::CameraQuality {
            return None;
        }
        let current = self.voice.effects.quality;
        Some(
            QUALITIES
                .into_iter()
                .map(|quality| {
                    MenuItem::plain(
                        &format!("settings-camera-quality-{quality:?}"),
                        quality_name(quality),
                        MenuAction::Setting(SettingChoice::CameraQuality(quality)),
                        false,
                    )
                    .with_radio(quality == current)
                })
                .collect(),
        )
    }

    /// Asks the SDK for `quality`; the row follows the SDK's word, and a refusal is said under
    /// the gallery. Bridge jobs may start in either order: an older choice never lands after a
    /// later one, and one overtaken says nothing.
    pub(crate) fn set_camera_quality(&mut self, quality: CameraEffectQuality) {
        let Some(sdk) = &self.sdk else { return };
        let effects = &mut self.voice.effects;
        effects.error = None;
        effects.quality_issued += 1;
        let issued = effects.quality_issued;
        let saves = effects.quality_saves.clone();
        let updates = sdk.updates();
        sdk.finish(move |client| async move {
            let mut latest = saves.lock().await;
            if issued <= *latest {
                return;
            }
            *latest = issued;
            match client.set_camera_effect_quality(quality).await {
                Ok(()) | Err(ClientError::Superseded) => {}
                Err(_) => updates.send(|shell| {
                    shell.voice.effects.error = Some(super::Failure::Save);
                    true
                }),
            }
        });
    }
}
