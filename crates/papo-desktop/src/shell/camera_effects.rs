//! Background menu under Test camera. The SDK persists choices and owns processing status.

use super::{SettingChoice, Shell};
use crate::{
    menu::{MenuAction, MenuItem},
    sdk_bridge::{RequestSlot, Sdk},
    strings,
};
use papo_sdk::{CameraBackground, CameraEffectStatus, MAX_CAMERA_IMAGE_BYTES};
use rune::{FileDialogOptions, Tx};
use std::{io::Read, path::PathBuf};

/// Options shared by the menu and the settings row.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Choice {
    Off,
    Light,
    Medium,
    Strong,
    Hills,
    Dusk,
    Custom,
}

impl Choice {
    fn selected(background: &CameraBackground) -> Self {
        match background {
            CameraBackground::Off => Self::Off,
            CameraBackground::Blur(0..=32) => Self::Light,
            CameraBackground::Blur(33..=74) => Self::Medium,
            CameraBackground::Blur(_) => Self::Strong,
            CameraBackground::Hills => Self::Hills,
            CameraBackground::Dusk => Self::Dusk,
            _ => Self::Custom,
        }
    }
}

#[derive(Default)]
pub(super) struct BackgroundRow {
    selection: Option<(Choice, CameraEffectStatus)>,
    request: RequestSlot,
    saves: std::sync::Arc<tokio::sync::Mutex<u64>>,
    issued: u64,
    error: Option<Failure>,
}

enum Failure {
    Read,
    Save,
}

impl BackgroundRow {
    pub(super) fn labels(&self) -> Option<(&'static str, &'static str)> {
        let (choice, status) = self.selection?;
        let hint = match self.error {
            Some(Failure::Read) => strings::camera_image_error(),
            Some(Failure::Save) => strings::camera_save_error(),
            None => strings::camera_effect_hint(status),
        };
        Some((strings::camera_effect_name(choice, false), hint))
    }
}

impl Shell {
    pub(super) fn watch_camera_effects(sdk: &Sdk<Shell>) {
        sdk.watch(|client, updates| async move {
            let Some(mut changes) = client.camera_effects() else {
                return;
            };
            loop {
                let selection = {
                    let state = changes.borrow_and_update();
                    (Choice::selected(&state.background), state.status)
                };
                updates.send(move |shell| {
                    shell.voice.effects.selection = Some(selection);
                    true
                });
                if changes.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    pub(super) fn background_items(&self) -> Vec<MenuItem> {
        let selected = self.voice.effects.selection.map(|(choice, _)| choice);
        [
            Choice::Off,
            Choice::Light,
            Choice::Medium,
            Choice::Strong,
            Choice::Hills,
            Choice::Dusk,
            Choice::Custom,
        ]
        .into_iter()
        .map(|choice| {
            MenuItem::plain(
                &format!("camera-background-{choice:?}"),
                strings::camera_effect_name(choice, true),
                MenuAction::Setting(SettingChoice::CameraBackground(choice)),
                false,
            )
            .with_radio(selected == Some(choice))
        })
        .collect()
    }

    pub(super) fn choose_background(&mut self, choice: Choice, tx: &mut Tx) {
        self.voice.effects.error = None;
        let background = match choice {
            Choice::Off => CameraBackground::Off,
            Choice::Light => CameraBackground::Blur(15),
            Choice::Medium => CameraBackground::Blur(55),
            Choice::Strong => CameraBackground::Blur(100),
            Choice::Hills => CameraBackground::Hills,
            Choice::Dusk => CameraBackground::Dusk,
            Choice::Custom => {
                let ticket = self.voice.effects.request.issue();
                let options = FileDialogOptions {
                    title: strings::camera_background().to_owned(),
                    ..Default::default()
                }
                .filter(
                    strings::settings_pictures(),
                    &["jpeg", "jpg", "png", "webp"],
                );
                tx.open_file(options, move |shell: &mut Shell, answer, _| {
                    if !shell.voice.effects.request.is_current(ticket) {
                        return;
                    }
                    match answer {
                        Ok(Some(path)) => shell.read_background(path),
                        Ok(None) => {}
                        Err(_) => shell.voice.effects.error = Some(Failure::Read),
                    }
                });
                return;
            }
        };
        self.save_background(background);
    }

    fn read_background(&mut self, path: PathBuf) {
        let Some(sdk) = &self.sdk else { return };
        sdk.request(
            self.voice.effects.request.issue(),
            |shell| &shell.voice.effects.request,
            move |_| async move {
                tokio::task::spawn_blocking(move || read_image(path))
                    .await
                    .ok()
                    .flatten()
            },
            |shell, result| {
                if let Some(image) = result {
                    shell.save_background(image);
                } else {
                    shell.voice.effects.error = Some(Failure::Read);
                }
                true
            },
        );
    }

    fn save_background(&mut self, background: CameraBackground) {
        let Some(sdk) = &self.sdk else { return };
        let ticket = self.voice.effects.request.issue();
        let updates = sdk.updates();
        // Bridge jobs may start in either order. An older Off must never undo a later effect.
        self.voice.effects.issued += 1;
        let issued = self.voice.effects.issued;
        let saves = self.voice.effects.saves.clone();
        sdk.finish(move |client| async move {
            let mut latest = saves.lock().await;
            if issued <= *latest {
                return;
            }
            *latest = issued;
            if client.set_camera_background(background).await.is_err() {
                updates.send(move |shell| {
                    if !shell.voice.effects.request.is_current(ticket) {
                        return false;
                    }
                    shell.voice.effects.error = Some(Failure::Save);
                    true
                });
            }
        });
    }
}

fn read_image(path: PathBuf) -> Option<CameraBackground> {
    let file = std::fs::File::open(path).ok()?;
    let mut bytes = Vec::new();
    file.take(MAX_CAMERA_IMAGE_BYTES as u64 + 1)
        .read_to_end(&mut bytes)
        .ok()?;
    (1..=MAX_CAMERA_IMAGE_BYTES)
        .contains(&bytes.len())
        .then(|| CameraBackground::Custom(bytes.into()))
}
