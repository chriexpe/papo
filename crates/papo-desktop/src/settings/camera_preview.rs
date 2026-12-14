//! Voice and video's camera preview. The idle row shows an avatar beside Test camera.
//! Testing puts the stop button above a full-width picture. The shell owns capture.

use rune::{El, SurfaceFit, col, el, row, text};

use super::chip::{Tone, chip};
use super::rows::{CameraPreview, Row};
use crate::design::settings::{ROW_INSET_PT, ROW_PADDING};
use crate::design::{
    Look, SPACE_LG, SPACE_MD, SPACE_SM, TILE_RADIUS, TYPE_BODY_MEDIUM, TYPE_CAPTION, TileInk,
    tile_avatar,
};
use crate::person_avatar::person_avatar;
use crate::shell::Shell;
use crate::strings;

/// The compact preview is 256 × 144 points.
const IDLE_HEIGHT_PT: f32 = 144.0;
/// Keep the controls stationary as frames arrive or a camera changes orientation.
const PREVIEW_ASPECT: f32 = 16.0 / 9.0;
/// The words beside the compact preview, at most this wide.
const WORDS_MAX_PT: f32 = 300.0;

pub(super) fn view(setting: &Row, preview: &CameraPreview, look: &Look) -> El {
    let title = text(setting.title.clone())
        .font(look.font(TYPE_BODY_MEDIUM))
        .color(look.palette.text_primary)
        .wrap();
    let content = if preview.testing {
        let stop = strings::settings_stop_test();
        let header = row()
            .w_full()
            .center_y()
            .gap(look.space(SPACE_MD))
            .child(title.grow(1.0).min_w(0.0))
            .child(chip(
                "settings-test-camera".to_owned(),
                stop,
                stop,
                Tone::Plain,
                |shell: &mut Shell, _| shell.stop_camera_test(),
                look,
            ));
        col()
            .gap(look.space(SPACE_MD))
            .child(header)
            .child(picture(preview, look).w_full().aspect_ratio(PREVIEW_ASPECT))
    } else {
        let start = strings::settings_test_camera();
        let button = chip(
            "settings-test-camera".to_owned(),
            start,
            start,
            Tone::Plain,
            |shell: &mut Shell, _| shell.start_camera_test(),
            look,
        );
        let words = col()
            .max_w(WORDS_MAX_PT)
            .min_w(0.0)
            .grow(1.0)
            .shrink()
            .gap(look.space(SPACE_MD))
            .child(title)
            .children(setting.sub.as_ref().map(|sub| {
                text(sub.clone())
                    .font(look.font(TYPE_CAPTION))
                    .color(look.palette.text_muted)
                    .wrap()
            }))
            .child(el().pt(look.space(SPACE_SM)).child(button));
        row()
            .gap(look.space(SPACE_LG))
            .center_y()
            .child(picture(preview, look).size(IDLE_HEIGHT_PT * PREVIEW_ASPECT, IDLE_HEIGHT_PT))
            .child(words)
    };
    content
        .key(setting.id.key())
        .w_full()
        .py(look.space(ROW_PADDING))
        .px(ROW_INSET_PT)
        .role("group")
        .label(setting.title.clone())
}

/// Fit the whole picture, including portrait cameras, without cropping or stretching.
fn picture(preview: &CameraPreview, look: &Look) -> El {
    let ink = TileInk::of(look);
    let radius = look.radius(TILE_RADIUS);
    let frame = el()
        .key("settings-camera-preview")
        .radius(radius)
        .clip_rounded(radius)
        .a11y_hidden();
    match &preview.picture {
        Some(surface) => frame.fill(ink.letterbox).child(
            el().pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0))
                .native_surface(surface, SurfaceFit::Fit),
        ),
        None => frame.fill(ink.surface).center().child(person_avatar(
            &preview.name,
            None,
            tile_avatar(IDLE_HEIGHT_PT),
            None,
            ink.surface,
            look,
        )),
    }
}
