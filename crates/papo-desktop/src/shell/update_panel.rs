//! Draws the update notice (`docs/design.md` §18): the pill one gap before the actions pill
//! while a newer release is known, and the panel that takes its place when pressed, as the pins
//! panel does: the release's title and ✕, "What's new" and the notes drawn as a message, then
//! what the phase allows (Download and Ignore this version, the progress and Cancel, Open
//! installer, the line after the hand-off, a failure and Try again).
//!
//! Owns these views; the state is `app_update`'s, the presses go to `shell::app_update`.

use papo_sdk::AvailableUpdate;
use papo_sdk_ui::message_content::MessageContent;
use rune::{Cx, El, KeyEvent, ScrollSpec, Tx, col, el, icon, row, text};

use super::Shell;
use crate::app_update::{Event, Phase};
use crate::confirm::{action_button, plain_button};
use crate::design::{
    FOCUS_RING_PT, HEADER_PILL_HEIGHT, Look, PILL_BUTTON_PT, PILL_ICON_PT, PressedKeyboard,
    RADIUS_PILL, SPACE_LG, SPACE_MD, SPACE_SM, Surfaces, TYPE_BODY, TYPE_BODY_STRONG, TYPE_SMALL,
    TYPE_TITLE,
};
use crate::strings;
use crate::timeline::content::{self, Doc, Draw};
use crate::timeline::{OpenTimeline, Style};

/// The pill's element key.
pub(crate) const UPDATE_PILL_KEY: &str = "update-pill";
/// The panel's element key.
pub(crate) const UPDATE_PANEL_KEY: &str = "update-panel";
/// The panel's widest (`size.panel`, as the pins panel's), in points.
const PANEL_MAX_PT: f32 = 440.0;
/// How much of the conversation's height the panel may take.
const PANEL_HEIGHT_SHARE: f32 = 0.7;
/// The download bar's thickness, in points.
const BAR_PT: f32 = 4.0;

/// How the pill shows in the header.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum PillForm {
    /// The icon and "Update".
    Labelled,
    /// The icon alone, in a compact header.
    Icon,
}

/// The pill, when one shows: with its label while the sidebar is docked, the icon alone while
/// it is folded, and none while a call pill shows (the call never gives up room for it).
pub(super) fn pill(
    shell: &Shell,
    call_shown: bool,
    sidebar_docked: bool,
    look: &Look,
) -> Option<El> {
    let notice = &shell.app_update.notice;
    if !notice.pill_shown() || notice.panel_open() || call_shown {
        return None;
    }
    let update = notice.phase().update()?;
    let form = if sidebar_docked {
        PillForm::Labelled
    } else {
        PillForm::Icon
    };
    let label = (form == PillForm::Labelled).then(|| {
        text(strings::update_pill())
            .font(look.font(TYPE_BODY_STRONG))
            .color(look.palette.text_primary)
    });
    Some(
        row()
            .key(UPDATE_PILL_KEY)
            .h(look.space(HEADER_PILL_HEIGHT))
            .px(look.space(SPACE_MD))
            .gap(look.space(SPACE_SM))
            .center_y()
            .radius(look.radius(RADIUS_PILL))
            .pill_surface(look)
            .role("button")
            .label(strings::update_pill_label(&update.version))
            .focusable(true)
            .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
            .hover(look.on_pill(look.palette.surface_pill_hover))
            .on_press(|shell: &mut Shell, tx: &mut Tx| {
                shell.update_event(Event::PillPressed, tx);
            })
            .child(icon(&crate::icons::DOWNLOAD, PILL_ICON_PT).color(look.palette.accent))
            .children(label),
    )
}

/// The panel, while it is open over the shown conversation.
pub(super) fn panel(shell: &Shell, style: &Style, cx: &Cx<Shell>) -> Option<El> {
    let notice = &shell.app_update.notice;
    if !notice.panel_open() {
        return None;
    }
    let phase = notice.phase();
    let update = phase.update()?;
    // Its notes' links go through the shown conversation, whose link rules apply.
    let open = shell.tabs.shown()?;
    let look = style.look;
    let [width_pt, height_pt] = cx
        .layout_size("conversation")
        .unwrap_or([PANEL_MAX_PT, 600.0]);
    let width = PANEL_MAX_PT
        .min(width_pt - 2.0 * look.space(SPACE_LG))
        .max(0.0);
    let title = strings::update_title(&update.version);
    let head = row()
        .w_full()
        .h(look.space(HEADER_PILL_HEIGHT))
        .pl(look.space(SPACE_LG))
        .pr(look.space(SPACE_SM))
        .gap(look.space(SPACE_SM))
        .center_y()
        .child(icon(&crate::icons::DOWNLOAD, PILL_ICON_PT).color(look.palette.accent))
        .child(
            text(title.clone())
                .font(look.font(TYPE_TITLE))
                .color(look.palette.text_primary)
                .role("heading"),
        )
        .child(el().grow(1.0))
        .child(close_button(&look));
    let body = col()
        .w_full()
        .px(look.space(SPACE_LG))
        .pb(look.space(SPACE_LG))
        .gap(look.space(SPACE_MD))
        .child(
            col()
                .w_full()
                .max_h(height_pt * PANEL_HEIGHT_SHARE)
                .scroll(ScrollSpec {
                    stick_bottom: false,
                })
                .gap(look.space(SPACE_SM))
                .child(
                    text(strings::update_whats_new())
                        .font(look.font(TYPE_BODY_STRONG))
                        .color(look.palette.text_primary),
                )
                .child(notes(update, open, style)),
        )
        .child(actions(phase, &look));
    Some(
        col()
            .key(UPDATE_PANEL_KEY)
            .w(width)
            .radius(look.radius(RADIUS_PILL))
            .pill_surface(&look)
            .role("dialog")
            .label(title)
            .pin(
                None,
                Some(look.space(SPACE_LG)),
                Some(look.space(SPACE_LG)),
                None,
            )
            .on_key(|shell: &mut Shell, event: &KeyEvent, tx| {
                if event.key == rune::Key::Escape {
                    shell.update_event(Event::PanelClosed, tx);
                    return true;
                }
                false
            })
            // Its keys are its own: Escape closes it.
            .floating::<Shell>(PressedKeyboard::TakenBySurface)
            .child(head)
            .child(body),
    )
}

/// The release notes, drawn as a message's body is (they are Markdown).
fn notes(update: &AvailableUpdate, open: &OpenTimeline, style: &Style) -> El {
    let content = MessageContent::parse(&update.notes);
    let doc = Doc::new(
        &content,
        &content::Context {
            resources: None,
            revealed: &[],
            jumbo: false,
        },
    );
    let draw = Draw {
        look: &style.look,
        key: open.key,
        // The notes are no message: nothing in them is looked up by this id.
        message: papo_sdk::Uuid::nil(),
        copied: None,
        edited: None,
        standalone: true,
        emoji: &style.emoji,
    };
    content::body::<Shell>(&doc, &draw)
}

/// What the phase allows, at the panel's foot.
fn actions(phase: &Phase, look: &Look) -> El {
    let buttons = |children: Vec<El>| {
        row()
            .w_full()
            .gap(look.space(SPACE_MD))
            .center_y()
            .justify_end()
            .children(children)
    };
    match phase {
        Phase::Quiet => el(),
        Phase::Available(_) => buttons(vec![ignore_button(look), download_button(look)]),
        Phase::Downloading {
            update,
            received_bytes,
            ..
        } => col()
            .w_full()
            .gap(look.space(SPACE_SM))
            .child(progress_bar(*received_bytes, update.size_bytes, look))
            .child(
                row()
                    .w_full()
                    .center_y()
                    .child(
                        text(strings::update_progress(*received_bytes, update.size_bytes))
                            .font(look.font(TYPE_SMALL))
                            .color(look.palette.text_secondary)
                            .grow(1.0),
                    )
                    .child(
                        plain_button("update-cancel", strings::update_cancel(), look).on_press(
                            |shell: &mut Shell, tx: &mut Tx| {
                                shell.update_event(Event::CancelPressed, tx);
                            },
                        ),
                    ),
            ),
        Phase::Checked { .. } => buttons(vec![
            row()
                .grow(1.0)
                .gap(look.space(SPACE_SM))
                .center_y()
                .child(icon(&crate::icons::CHECK, PILL_ICON_PT).color(look.palette.accent))
                .child(
                    text(strings::update_checked())
                        .font(look.font(TYPE_BODY))
                        .color(look.palette.text_primary),
                ),
            action_button(
                "update-open-installer",
                strings::update_open_installer(),
                false,
                look,
            )
            .on_press(|shell: &mut Shell, tx: &mut Tx| {
                shell.update_event(Event::OpenInstallerPressed, tx);
            }),
        ]),
        Phase::Handed { .. } => text(strings::update_after())
            .font(look.font(TYPE_BODY))
            .color(look.palette.text_secondary)
            .wrap(),
        Phase::Failed { .. } => buttons(vec![
            text(strings::update_failed())
                .font(look.font(TYPE_BODY))
                .color(look.palette.danger)
                .grow(1.0),
            ignore_button(look),
            plain_button("update-retry", strings::update_retry(), look).on_press(
                |shell: &mut Shell, tx: &mut Tx| {
                    shell.update_event(Event::DownloadPressed, tx);
                },
            ),
        ]),
    }
}

fn download_button(look: &Look) -> El {
    action_button("update-download", strings::update_download(), false, look).on_press(
        |shell: &mut Shell, tx: &mut Tx| {
            shell.update_event(Event::DownloadPressed, tx);
        },
    )
}

fn ignore_button(look: &Look) -> El {
    plain_button("update-ignore", strings::update_ignore(), look).on_press(
        |shell: &mut Shell, tx: &mut Tx| {
            shell.update_event(Event::IgnorePressed, tx);
        },
    )
}

/// ✕ in the panel's head.
fn close_button(look: &Look) -> El {
    row()
        .key("update-close")
        .size(PILL_BUTTON_PT, PILL_BUTTON_PT)
        .center()
        .radius(super::header::header_button_radius(look))
        .role("button")
        .label(strings::update_close())
        .focusable(true)
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .hover(look.on_pill(look.palette.surface_pill_hover))
        .on_press(|shell: &mut Shell, tx: &mut Tx| {
            shell.update_event(Event::PanelClosed, tx);
        })
        .child(icon(&crate::icons::X, PILL_ICON_PT).color(look.palette.text_secondary))
}

/// The download's bar: the received share of the file's size in the accent, over the track.
fn progress_bar(received_bytes: u64, total_bytes: u64, look: &Look) -> El {
    #[expect(
        clippy::cast_precision_loss,
        reason = "a share for a bar a few hundred points wide"
    )]
    let share = if total_bytes == 0 {
        0.0
    } else {
        (received_bytes as f32 / total_bytes as f32).clamp(0.0, 1.0)
    };
    row()
        .w_full()
        .h(BAR_PT)
        .radius(BAR_PT / 2.0)
        .fill(look.palette.line_strong)
        .role("progressbar")
        .child(
            el().w_frac(share)
                .h(BAR_PT)
                .radius(BAR_PT / 2.0)
                .fill(look.palette.accent),
        )
}
