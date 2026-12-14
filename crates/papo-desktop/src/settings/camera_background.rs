//! Background controls below Test camera. Each picture is a local preview made off-thread.
//! The shell handles selection, imports and removal.

use super::chip::{Tone, chip, idle_chip};
use super::rows::Row;
use crate::design::settings::{ROW_INSET_PT, ROW_PADDING};
use crate::design::{
    FOCUS_RING_PT, Look, PILL_OUTLINE_PT, RADIUS_CONTROL, ROW_ICON_PT, SPACE_MD, SPACE_SM,
    TYPE_BODY_MEDIUM, TYPE_CAPTION,
};
use crate::icons::{CHECK, IMAGE_OFF, TRASH};
use crate::shell::Shell;
use crate::shell::camera_effects::{BackgroundFacts, Choice, Edit, Picture};
use crate::strings;
use rune::{El, Tx, col, el, icon, row, text};

const WIDTH_PT: f32 = 96.0;
const HEIGHT_PT: f32 = 54.0;

pub(super) fn view(setting: &Row, background: &BackgroundFacts, look: &Look) -> El {
    let mut controls = row().center_y().flex_wrap().gap(look.space(SPACE_MD));
    for choice in [Choice::Off, Choice::Blur] {
        let name = strings::camera_effect_name(choice, 0);
        let active = background.selected == choice;
        controls = controls.child(
            chip(
                format!("camera-background-{choice:?}"),
                &name,
                &name,
                if active { Tone::Accent } else { Tone::Plain },
                move |shell, _| shell.choose_background(choice),
                look,
            )
            .checked(active),
        );
    }
    let add = strings::camera_add_image();
    let key = "camera-background-add".to_owned();
    controls = controls.child(if background.edit == Edit::Idle {
        chip(key, add, add, Tone::Plain, Shell::add_background, look)
    } else {
        idle_chip(key, add, add, Tone::Plain, look)
    });
    let mut images = row().w_full().flex_wrap().gap(look.space(SPACE_MD));
    let mut number = 0;
    for picture in &*background.pictures {
        if matches!(picture.choice, Choice::Saved(_)) {
            number += 1;
        }
        let name = strings::camera_effect_name(picture.choice, number);
        images = images.child(tile(picture, &name, background, look));
    }
    col()
        .key(setting.id.key())
        .w_full()
        .py(look.space(ROW_PADDING))
        .px(ROW_INSET_PT)
        .gap(look.space(SPACE_MD))
        .role("group")
        .label(setting.title.clone())
        .child(
            row()
                .w_full()
                .flex_wrap()
                .center_y()
                .gap(look.space(SPACE_MD))
                .child(
                    text(setting.title.clone())
                        .font(look.font(TYPE_BODY_MEDIUM))
                        .color(look.palette.text_primary)
                        .grow(1.0)
                        .min_w(0.0)
                        .wrap(),
                )
                .child(controls),
        )
        .child(images)
        .child(
            text(background.hint)
                .font(look.font(TYPE_CAPTION))
                .color(look.palette.text_muted)
                .wrap(),
        )
}

fn tile(picture: &Picture, name: &str, background: &BackgroundFacts, look: &Look) -> El {
    let active = background.selected == picture.choice;
    let choice = picture.choice;
    let key = format!("camera-background-{choice:?}");
    let radius = look.radius(RADIUS_CONTROL);
    let ink = if active {
        look.palette.accent
    } else {
        look.palette.line_strong
    };
    let frame = el()
        .size(WIDTH_PT, HEIGHT_PT)
        .radius(radius)
        .clip_rounded(radius)
        .border(
            if active {
                FOCUS_RING_PT.0
            } else {
                PILL_OUTLINE_PT
            },
            ink,
        );
    let frame = match &picture.pixels {
        Some(pixels) => frame.pixels(pixels),
        None => frame
            .center()
            .child(icon(&IMAGE_OFF, ROW_ICON_PT).color(look.palette.text_muted)),
    };
    let pick = el()
        .key(key.clone())
        .radius(radius)
        .role("button")
        .label(name.to_owned())
        .checked(active)
        .child(frame);
    let pick = if picture.pixels.is_none()
        || matches!(background.edit, Edit::Removing(id) if choice == Choice::Saved(id))
    {
        pick.disabled(true)
    } else {
        pick.focusable(true)
            .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
            .on_press(move |shell: &mut Shell, _: &mut Tx| shell.choose_background(choice))
    };
    let mut caption = row().w_full().center_y().gap(look.space(SPACE_SM)).child(
        text(name.to_owned())
            .font(look.font(TYPE_CAPTION))
            .color(look.palette.text_primary)
            .grow(1.0)
            .min_w(0.0),
    );
    if active {
        caption = caption.child(icon(&CHECK, ROW_ICON_PT).color(look.palette.accent));
    } else if let Choice::Saved(id) = choice
        && background.edit == Edit::Idle
        && background.picking != Some(id)
    {
        caption = caption.child(
            el().key(format!("{key}-remove"))
                .role("button")
                .label(strings::tray_remove(name))
                .focusable(true)
                .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
                .on_press(move |shell: &mut Shell, _: &mut Tx| shell.remove_background(id))
                .child(icon(&TRASH, ROW_ICON_PT).color(look.palette.text_secondary)),
        );
    }
    col()
        .w(WIDTH_PT)
        .gap(look.space(SPACE_SM))
        .child(pick)
        .child(caption)
}
