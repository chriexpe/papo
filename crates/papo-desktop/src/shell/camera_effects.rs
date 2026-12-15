//! Desktop camera controls and request ordering. The SDK owns the active effect,
//! last blur strength and saved images. Gallery decoding stays on blocking workers.

mod gallery;
pub(crate) mod quality;

use super::Shell;
use crate::{
    sdk_bridge::{RequestSlot, Sdk},
    strings,
};
use papo_sdk::{CameraBackground, CameraEffectQuality, CameraEffectStatus, CameraImageId};
use rune::{FileDialogOptions, Pixels, Tx};
use std::{path::PathBuf, sync::Arc};

const DEFAULT_BLUR: u8 = 55;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Choice {
    Off,
    Blur,
    Hills,
    Dusk,
    Saved(CameraImageId),
}

#[derive(Clone, Debug)]
pub(crate) struct Picture {
    pub(crate) choice: Choice,
    pub(crate) pixels: Option<Pixels>,
}

#[derive(Clone, Debug)]
pub(crate) struct BackgroundFacts {
    pub(crate) selected: Choice,
    pub(crate) edit: Edit,
    pub(crate) picking: Option<CameraImageId>,
    pub(crate) strength: u8,
    pub(crate) hint: &'static str,
    pub(crate) pictures: Arc<[Picture]>,
    /// The processing quality asked for.
    pub(crate) quality: CameraEffectQuality,
}

#[derive(Default)]
pub(super) struct BackgroundRow {
    selection: Option<(Choice, CameraEffectStatus)>,
    strength: Option<u8>,
    quality: CameraEffectQuality,
    pub(super) draft: Option<u8>,
    pictures: Arc<[Picture]>,
    gallery: RequestSlot,
    edit: Edit,
    picking: Option<CameraImageId>,
    request: RequestSlot,
    saves: Arc<tokio::sync::Mutex<u64>>,
    issued: u64,
    /// Background quality's own ordering, as `saves` and `issued` for the background.
    quality_saves: Arc<tokio::sync::Mutex<u64>>,
    quality_issued: u64,
    error: Option<Failure>,
}

#[derive(Default, Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Edit {
    #[default]
    Idle,
    Loading,
    Importing,
    Removing(CameraImageId),
}

#[derive(Debug)]
enum Failure {
    Read,
    Save,
    Full,
}

impl BackgroundRow {
    pub(super) fn facts(&self) -> Option<BackgroundFacts> {
        let (selected, status) = self.selection?;
        let hint = match self.error {
            Some(Failure::Read) => strings::camera_image_error(),
            Some(Failure::Save) => strings::camera_save_error(),
            Some(Failure::Full) => strings::camera_library_full(),
            None => strings::camera_effect_hint(status),
        };
        Some(BackgroundFacts {
            selected,
            edit: self.edit,
            picking: self.picking,
            hint,
            strength: self.draft.or(self.strength).unwrap_or(DEFAULT_BLUR),
            pictures: self.pictures.clone(),
            quality: self.quality,
        })
    }
}

impl Shell {
    pub(super) fn watch_camera_effects(sdk: &Sdk<Shell>) {
        sdk.watch(|client, updates| async move {
            let Some(mut changes) = client.camera_effects() else {
                return;
            };
            let original = changes.borrow().background.clone();
            let mut migration = gallery::keep_original(&client, original).await.err();
            let mut last = None;
            loop {
                let state = changes.borrow_and_update().clone();
                let choice = match last {
                    Some((revision, choice)) if revision == state.revision() => choice,
                    _ => match &state.background {
                        CameraBackground::Off => Choice::Off,
                        CameraBackground::Blur(_) => Choice::Blur,
                        CameraBackground::Hills => Choice::Hills,
                        CameraBackground::Dusk => Choice::Dusk,
                        background @ CameraBackground::Custom(_) => {
                            let background = background.clone();
                            let Ok(id) = tokio::task::spawn_blocking(move || {
                                papo_sdk::chosen_camera_image(&background)
                            })
                            .await
                            else {
                                break;
                            };
                            id.map_or(Choice::Off, Choice::Saved)
                        }
                        _ => break,
                    },
                };
                let first = last.is_none();
                last = Some((state.revision(), choice));
                let failure = migration.take();
                updates.send(move |shell| {
                    let row = &mut shell.voice.effects;
                    if failure.is_some() {
                        row.error = failure;
                    }
                    if let Choice::Saved(id) = choice
                        && row.picking == Some(id)
                    {
                        row.picking = None;
                    }
                    row.selection = Some((choice, state.status));
                    row.strength = state.last_blur;
                    row.quality = state.quality;
                    if first && shell.settings.is_some() {
                        shell.load_backgrounds();
                    }
                    true
                });
                if changes.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    pub(super) fn load_backgrounds(&mut self) {
        let Some(sdk) = &self.sdk else { return };
        let row = &mut self.voice.effects;
        if row.selection.is_none() || !row.pictures.is_empty() || row.edit != Edit::Idle {
            return;
        }
        row.edit = Edit::Loading;
        sdk.request(
            row.gallery.issue(),
            |shell| &shell.voice.effects.gallery,
            gallery::load,
            |shell, result| {
                shell.voice.effects.edit = Edit::Idle;
                match result {
                    Ok(pictures) => shell.voice.effects.pictures = pictures.into(),
                    Err(error) => shell.voice.effects.error = Some(error),
                }
                true
            },
        );
    }

    pub(super) fn change_blur(&mut self, value: f32, done: bool) {
        #[expect(
            clippy::cast_possible_truncation,
            clippy::cast_sign_loss,
            reason = "rounded percentage in 0..=100"
        )]
        let strength = (value.clamp(0.0, 1.0) * 100.0).round() as u8;
        self.voice.effects.draft = (!done).then_some(strength);
        if done {
            self.voice.effects.picking = None;
            self.voice.effects.error = None;
            self.save_background(CameraBackground::Blur(strength));
        }
    }

    pub(crate) fn choose_background(&mut self, choice: Choice) {
        self.voice.effects.error = None;
        self.voice.effects.draft = None;
        self.voice.effects.picking = None;
        let background = match choice {
            Choice::Off => CameraBackground::Off,
            Choice::Blur => {
                CameraBackground::Blur(self.voice.effects.strength.unwrap_or(DEFAULT_BLUR))
            }
            Choice::Hills => CameraBackground::Hills,
            Choice::Dusk => CameraBackground::Dusk,
            Choice::Saved(id) => {
                if self.voice.effects.edit == Edit::Removing(id) {
                    return;
                }
                self.voice.effects.picking = Some(id);
                let Some(sdk) = &self.sdk else { return };
                sdk.request(
                    self.voice.effects.request.issue(),
                    |shell| &shell.voice.effects.request,
                    move |client| async move { client.saved_camera_image(id).await.ok().flatten() },
                    |shell, bytes| {
                        if let Some(bytes) = bytes {
                            shell.save_background(CameraBackground::Custom(bytes));
                        } else {
                            shell.voice.effects.picking = None;
                            shell.voice.effects.error = Some(Failure::Read);
                        }
                        true
                    },
                );
                return;
            }
        };
        self.save_background(background);
    }

    pub(crate) fn add_background(&mut self, tx: &mut Tx) {
        if self.voice.effects.edit != Edit::Idle {
            return;
        }
        self.voice.effects.picking = None;
        self.voice.effects.error = None;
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
    }

    fn read_background(&mut self, path: PathBuf) {
        let Some(sdk) = &self.sdk else { return };
        let ticket = self.voice.effects.request.issue();
        let updates = sdk.updates();
        self.voice.effects.edit = Edit::Importing;
        // A later mode change supersedes selection, but the import still belongs in the gallery.
        sdk.finish(move |client| async move {
            let result = gallery::import(client, path).await;
            updates.send(move |shell| {
                let row = &mut shell.voice.effects;
                row.edit = Edit::Idle;
                let current = row.request.is_current(ticket);
                match result {
                    Ok((background, picture)) => {
                        let choice = picture.choice;
                        if !row.pictures.iter().any(|p| p.choice == choice) {
                            let mut pictures = row.pictures.to_vec();
                            pictures.push(picture);
                            row.pictures = pictures.into();
                        }
                        if current && let Choice::Saved(id) = choice {
                            row.picking = Some(id);
                        }
                        if current {
                            shell.save_background(background);
                        }
                    }
                    Err(error) if current => shell.voice.effects.error = Some(error),
                    Err(_) => {}
                }
                true
            });
        });
    }

    pub(crate) fn remove_background(&mut self, id: CameraImageId) {
        let Some(sdk) = &self.sdk else { return };
        let row = &mut self.voice.effects;
        if row.edit != Edit::Idle
            || row.picking == Some(id)
            || row
                .selection
                .is_some_and(|(choice, _)| choice == Choice::Saved(id))
        {
            return;
        }
        row.error = None;
        row.edit = Edit::Removing(id);
        let updates = sdk.updates();
        sdk.finish(move |client| async move {
            let removed = client.remove_camera_image(id).await.is_ok();
            updates.send(move |shell| {
                let row = &mut shell.voice.effects;
                row.edit = Edit::Idle;
                if removed {
                    let mut pictures = row.pictures.to_vec();
                    pictures.retain(|p| p.choice != Choice::Saved(id));
                    row.pictures = pictures.into();
                } else {
                    shell.voice.effects.error = Some(Failure::Save);
                }
                true
            });
        });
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
                    shell.voice.effects.picking = None;
                    shell.voice.effects.error = Some(Failure::Save);
                    true
                });
            }
        });
    }
}

#[cfg(test)]
impl BackgroundRow {
    pub(super) fn for_test(choice: Choice, pictures: Vec<Picture>) -> Self {
        Self {
            selection: Some((choice, CameraEffectStatus::Idle)),
            strength: Some(37),
            pictures: pictures.into(),
            ..Self::default()
        }
    }
}
