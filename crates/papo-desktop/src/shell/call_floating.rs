//! The floating video (`docs/design.md` §17.4, §17.12): picture in picture, one picture of the
//! call (the stage's spotlight, else the newest share, else the newest camera:
//! `Spotlight::featured`) one gap under the floating pill with its left edge on the pill's, 360 pt
//! wide or up to 8 pt from the conversation's right edge, whichever is less, and as tall as its
//! picture's shape, never past the composer's lines nor into the header (a tall picture is
//! narrower); never more than 40 % of the conversation's width or height (Christian, 2026-12-14),
//! so a phone's upright camera doesn't cover the chat; with the call's controls above your account (the sidebar docked) it floats in the
//! conversation's bottom-left corner, 16 pt in, above the composer. It shows only someone else's video that is on, and never
//! in the call's own channel: there the stage is the call.
//!
//! Nothing sits on the picture at rest but why it doesn't move, while the server paused it for
//! your connection (`call_stage::paused`): its name chip, Full screen and ✕ come with the pointer or
//! the keyboard. Someone talking who isn't on the picture shows in a 48 pt inset in its
//! bottom-right corner, 8 pt in, ringed: their camera, else their avatar (the viewer's talker
//! inset at its size).
//!
//! Owns the floating video's place and look; whether it shows is `call_presentation`'s.

use papo_sdk::VideoKind;
use rune::{Curve, Cx, Easing, El, SurfaceFit, Transition, el, icon, row, text};

use super::Shell;
use super::call_presentation::featured_video;
use crate::call::shown::Person;
use crate::call_layout::tile_aspect;
use crate::call_pill::CALL_PILL_KEY;
use crate::call_presentation::Elsewhere;
use crate::call_spotlight::TileKey;
use crate::call_stage::paused::{paused_words, still_notice};
use crate::call_video::CallVideo;
use crate::call_videos::VideoKey;
use crate::design::{
    Look, PIP_TALKER_INSET_PT, PIP_TALKER_PT, PressedKeyboard, SPACE_LG, STUCK_PICTURE_OPACITY,
    Surfaces, TILE_BUTTON_GAP_PT, TILE_BUTTON_ICON_PT, TILE_BUTTON_PT, TILE_CHIP_GAP_PT,
    TILE_CHIP_INSET_PT, TILE_CHIP_MARK_PT, TILE_CHIP_PAD_PT, TILE_CHIP_PT, TILE_CHIP_RADIUS,
    TILE_RADIUS, TILE_RING_PT, TYPE_SMALL_MEDIUM, TileInk, row_avatar,
};
use crate::icons::{FULLSCREEN, SCREEN_SHARE, X};
use crate::message_media::video_bar::tint;
use crate::person_avatar::person_avatar;
use crate::strings;
use crate::voice_settings::CallControls;

/// The floating video's width, at most (§17.4).
const FLOATING_WIDTH_PT: f32 = 360.0;
/// The most of the conversation's width, and of its height, it takes.
const FLOATING_SHARE: f32 = 0.4;
/// Its least distance from the conversation's right edge.
const FLOATING_EDGE_PT: f32 = 8.0;
/// Its distance from the conversation's left edge, above your account's pill (§17.3).
const FLOATING_CORNER_PT: f32 = 16.0;
/// The floating video's key.
pub(crate) const FLOATING_VIDEO_KEY: &str = "call-floating-video";

impl Shell {
    /// The picture the floating video shows, while it shows.
    pub(super) fn floating_tile(&self) -> Option<TileKey> {
        if self.calls.presentation.elsewhere() != Elsewhere::Video {
            return None;
        }
        // Only beside a pill that shows the call.
        self.call_pill()?;
        let stage = self.call_stage_elsewhere()?;
        featured_video(&self.calls.spotlight, stage.people())
    }

    /// Picture in picture is on screen.
    pub(super) fn floating_video_shown(&self) -> bool {
        self.window.presence == super::Presence::Shown && self.floating_tile().is_some()
    }

    /// The floating video, pinned in the window; none while it doesn't show.
    pub(super) fn floating_video_view(&self, cx: &Cx<Shell>, look: &Look) -> Option<El> {
        let tile = self.floating_tile()?;
        let stage = self.call_stage_elsewhere()?;
        let person = stage
            .people()
            .iter()
            .find(|person| person.user == tile.user)?;
        let video = self
            .calls
            .videos
            .video(VideoKey::Person(tile.user, tile.kind))
            .filter(|video| video.has_picture());
        let aspect = tile_aspect(video.and_then(CallVideo::picture_aspect));
        let [conv_x, conv_y, conv_w, conv_h] = self.conversation_rect;
        let gap = look.space(SPACE_LG);
        let (x, top) = match self.call_controls_place() {
            CallControls::Floating => {
                let [pill_x, pill_y, _, pill_h] = cx.layout(CALL_PILL_KEY)?;
                (pill_x, Some(pill_y + pill_h + gap))
            }
            CallControls::AboveAccount => (conv_x + FLOATING_CORNER_PT, None),
        };
        // Never past the composer's lines, nor into the header.
        let bottom_pt = conv_y + conv_h - self.floating_insets_pt[1] - gap;
        let top_pt = top.unwrap_or(conv_y + self.floating_insets_pt[0] + gap);
        let (width, height) = floating_size(
            [conv_w, conv_h],
            [conv_x + conv_w - FLOATING_EDGE_PT - x, bottom_pt - top_pt],
            aspect,
        );
        let y = top.unwrap_or(bottom_pt - height);
        let ink = TileInk::of(look);
        let radius = look.radius(TILE_RADIUS);
        let own_name = person.name.as_deref().unwrap_or(strings::someone());
        let name = match tile.kind {
            VideoKind::Screen => strings::call_screen_of(own_name),
            VideoKind::Camera => own_name.to_owned(),
        };
        let mut floating = el()
            .key(FLOATING_VIDEO_KEY)
            .pin(Some(x), Some(y), None, None)
            .size(width, height)
            .radius(radius)
            .clip_rounded(radius)
            .fill(ink.letterbox)
            .hover_group()
            // No opacity entrance: its glass chip would show solid while it faded in.
            .transition(Transition::identity())
            .hover_motion(fade(), fade())
            // The rows under it don't light through it, nor take a press or a right click.
            .floating::<Shell>(PressedKeyboard::StaysWhereItWas)
            .role("region")
            .label(name.clone());
        let paused = paused_words(&stage, person, tile.kind);
        if let Some(video) = video {
            floating = floating.child(
                el().pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0))
                    .native_surface(video.surface(), SurfaceFit::Fit)
                    .opacity(if paused.is_some() {
                        STUCK_PICTURE_OPACITY
                    } else {
                        1.0
                    })
                    .a11y_hidden(),
            );
        }
        floating =
            floating.children(paused.map(|words| still_notice(words, [width, height], look)));
        let (chip, close) = floating_marks(&name, tile.kind, &ink, look);
        // Someone talking who isn't on the picture: in its corner, as in the viewer.
        let talker = super::call_viewer::talking(tile, stage.people())
            .map(|talker| self.floating_talker(talker, &ink, look));
        Some(
            floating
                .children(talker)
                .child(
                    el().pin(
                        Some(TILE_CHIP_INSET_PT),
                        None,
                        None,
                        Some(TILE_CHIP_INSET_PT),
                    )
                    .group_opacity(0.0, 1.0)
                    .child(chip),
                )
                .child(
                    row()
                        .pin(
                            None,
                            Some(TILE_CHIP_INSET_PT),
                            Some(TILE_CHIP_INSET_PT),
                            None,
                        )
                        .gap(TILE_BUTTON_GAP_PT)
                        .group_opacity(0.0, 1.0)
                        .child(full_screen(tile, &ink))
                        .child(close),
                ),
        )
    }

    /// The talker's inset in the floating video's bottom-right corner: their camera while it
    /// has a picture (as tall as the inset, as wide as its shape), else their avatar; ringed.
    fn floating_talker(&self, person: &Person, ink: &TileInk, look: &Look) -> El {
        let video = self
            .calls
            .videos
            .video(VideoKey::Person(person.user, VideoKind::Camera))
            .filter(|video| person.camera && video.has_picture())
            // Paused, its last frame would talk with a still face.
            .filter(|_| !person.video_paused(VideoKind::Camera));
        let aspect = video
            .and_then(CallVideo::picture_aspect)
            .map_or(1.0, |aspect| tile_aspect(Some(aspect)));
        let width = (PIP_TALKER_PT * aspect).round();
        let radius = look.radius(TILE_RADIUS);
        let name = person.name.as_deref().unwrap_or(strings::someone());
        let photos = self.avatar_photos();
        let photo = self
            .call
            .active()
            .and_then(|active| photos.user(active.account, person.user));
        let face = match video {
            Some(video) => el()
                .pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0))
                .native_surface(video.surface(), SurfaceFit::Fit),
            None => el()
                .pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0))
                .child(person_avatar(
                    name,
                    photo,
                    row_avatar(PIP_TALKER_PT),
                    None,
                    ink.surface,
                    look,
                )),
        };
        el().key(format!("{FLOATING_VIDEO_KEY}-talker"))
            .pin(
                None,
                None,
                Some(PIP_TALKER_INSET_PT),
                Some(PIP_TALKER_INSET_PT),
            )
            .size(width, PIP_TALKER_PT)
            .radius(radius)
            .clip_rounded(radius)
            .fill(ink.surface)
            .role("img")
            .label(strings::call_person(name, true, person.audio))
            .child(face.a11y_hidden())
            .child(
                el().pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0))
                    .radius(radius)
                    .border(TILE_RING_PT, ink.ring)
                    .a11y_hidden(),
            )
    }
}

/// The floating video's name chip (bottom left) and its ✕ (top right), both shown only with
/// the pointer or the keyboard on it: tinted, not glass, so they fade.
/// The floating video's size in points for a picture of `aspect` (width ÷ height): 360 wide at
/// most, and no more of the conversation (`conversation`, width and height) than its share, nor of
/// the `room` it has (to the right edge, and between the pill or header and the composer). A tall
/// picture is narrower. Never smaller than its two buttons.
fn floating_size(conversation: [f32; 2], room: [f32; 2], aspect: f32) -> (f32, f32) {
    let least = TILE_BUTTON_PT * 2.0;
    let mut width = FLOATING_WIDTH_PT
        .min(conversation[0] * FLOATING_SHARE)
        .min(room[0])
        .max(least);
    let tallest = room[1].min(conversation[1] * FLOATING_SHARE).max(least);
    if width / aspect > tallest {
        width = (tallest * aspect).floor();
    }
    (width, (width / aspect).round())
}

fn floating_marks(name: &str, kind: VideoKind, ink: &TileInk, look: &Look) -> (El, El) {
    let mark = (kind == VideoKind::Screen).then_some(&SCREEN_SHARE);
    let chip = tint(
        row()
            .h(TILE_CHIP_PT)
            .px(TILE_CHIP_PAD_PT)
            .gap(TILE_CHIP_GAP_PT)
            .center_y()
            .radius(look.radius(TILE_CHIP_RADIUS))
            .children(mark.map(|mark| icon(mark, TILE_CHIP_MARK_PT).color(ink.chip_ink)))
            .child(
                text(name.to_owned())
                    .font(look.font(TYPE_SMALL_MEDIUM))
                    .color(ink.chip_ink)
                    .max_lines(1),
            ),
    )
    .a11y_hidden();
    let close = tint(
        el().key(format!("{FLOATING_VIDEO_KEY}-close"))
            .size(TILE_BUTTON_PT, TILE_BUTTON_PT)
            .radius(TILE_BUTTON_PT / 4.0)
            .center()
            .role("button")
            .label(strings::call_hide_video())
            .focusable(true)
            .press_on_return()
            .on_press(|shell: &mut Shell| shell.call_video_pressed())
            .child(
                icon(&X, TILE_BUTTON_ICON_PT)
                    .color(ink.chip_ink)
                    .a11y_hidden(),
            ),
    );
    (chip, close)
}

/// The floating video's Full screen: the call viewer on its picture.
fn full_screen(tile: TileKey, ink: &TileInk) -> El {
    let key = format!("{FLOATING_VIDEO_KEY}-full-screen");
    let from = key.clone();
    tint(
        el().key(key)
            .size(TILE_BUTTON_PT, TILE_BUTTON_PT)
            .radius(TILE_BUTTON_PT / 4.0)
            .center()
            .role("button")
            .label(strings::call_full_screen())
            .focusable(true)
            .press_on_return()
            .on_press(move |shell: &mut Shell, tx: &mut rune::Tx| {
                shell.call_full_screen_pressed(tile, from.clone(), tx);
            })
            .child(
                icon(&FULLSCREEN, TILE_BUTTON_ICON_PT)
                    .color(ink.chip_ink)
                    .a11y_hidden(),
            ),
    )
}

/// The 120 ms fade its buttons come and go with (the video cells' own).
fn fade() -> Curve {
    Curve::tween(crate::design::VIDEO_FADE_S, Easing::EASE_OUT)
}

#[cfg(test)]
mod tests {
    use super::floating_size;

    #[test]
    fn an_upright_phone_camera_takes_at_most_two_fifths_of_a_small_chat() {
        // A 1280 × 800 window's conversation, the picture 9 : 16.
        let (width, height) = floating_size([900.0, 700.0], [880.0, 600.0], 9.0 / 16.0);
        assert!(height <= 280.0, "{height}");
        assert!((width / height - 9.0 / 16.0).abs() < 0.01);
    }

    #[test]
    fn a_wide_picture_keeps_its_360_in_a_large_chat() {
        let (width, height) = floating_size([1600.0, 1000.0], [1500.0, 900.0], 16.0 / 9.0);
        assert!((width - 360.0).abs() < f32::EPSILON);
        assert!((height - 203.0).abs() < f32::EPSILON);
    }

    #[test]
    fn a_narrow_chat_narrows_the_picture() {
        let (width, _) = floating_size([500.0, 900.0], [490.0, 800.0], 16.0 / 9.0);
        assert!((width - 200.0).abs() < f32::EPSILON);
    }
}
