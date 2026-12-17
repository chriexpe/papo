//! A nonmodal, source-bound reader. Only explicit link and media actions leave the reader.

use super::Shell;
use crate::design::{
    Look, PILL_ICON_PT, PILL_OUTLINE_PT, PressedKeyboard, RADIUS_CONTROL, RADIUS_PILL,
    READER_HEIGHT_SHARE, READER_MIN_SIDE_PT, READER_WIDTH_PT, SPACE_LG, SPACE_MD, SPACE_SM,
    Surfaces, TYPE_BODY_STRONG, TYPE_TITLE,
};
use crate::link_cards::words;
use crate::message_media::{
    received::{MediaAt, picture_cell},
    single_box,
};
use crate::timeline::rows::message_part_key;
use crate::{icons, link_cards, strings};
use papo_sdk::Uuid;
use papo_sdk_ui::{LinkCard, LinkPreview, MediaBounds, MediaFit, media_box};
use rune::{Cx, El, Key, KeyEvent, ScrollSpec, Tx, col, el, icon, row, text};

const PANEL: &str = "quick-preview";
mod toolbar;
use toolbar::toolbar;

pub(super) struct Reader {
    pub(super) at: MediaAt,
    pub(super) embed: Uuid,
    source: std::sync::Weak<papo_sdk::Message>,
    copied: Option<(&'static str, f64)>,
}

impl Shell {
    pub(super) fn open_reader(&mut self, at: MediaAt, embed: Uuid, tx: &mut Tx) {
        let Some(message) = self.message_at(at) else {
            return;
        };
        self.content.preview = Some(Reader {
            source: std::sync::Arc::downgrade(&message),
            at,
            embed,
            copied: None,
        });
        self.want_media();
        tx.focus(PANEL, true);
    }

    fn dismiss_reader(&mut self, tx: &mut Tx) {
        if let Some(reader) = self.content.preview.take() {
            tx.focus(message_part_key(reader.at.message), true);
        }
    }

    fn reader_card(&self, reader: &Reader) -> Option<LinkPreview> {
        let preview = self.preview_at(reader.at)?;
        match &preview {
            LinkPreview::Card(card) if card.embed == reader.embed && card.opens_preview() => {
                Some(preview)
            }
            _ => None,
        }
    }

    pub(super) fn poll_reader(&mut self, clock_s: f64) -> bool {
        let Some(reader) = &self.content.preview else {
            return false;
        };
        // Avoid projecting the message on each frame. Revalidate when a message is replaced.
        let current = self.message_at(reader.at);
        if !self.conversations.settings().link_previews || current.is_none() {
            self.content.preview = None;
            return true;
        }
        if let Some(message) = current
            && !reader.source.ptr_eq(&std::sync::Arc::downgrade(&message))
        {
            if self.reader_card(reader).is_some() {
                if let Some(reader) = &mut self.content.preview {
                    reader.source = std::sync::Arc::downgrade(&message);
                }
                return true;
            }
            self.content.preview = None;
            return true;
        }
        if let Some(reader) = &mut self.content.preview
            && reader.copied.is_some_and(|(_, end)| clock_s >= end)
        {
            reader.copied = None;
            return true;
        }
        false
    }

    pub(super) fn quick_preview(&self, look: &Look, cx: &Cx<Shell>) -> Option<El> {
        let reader = self.content.preview.as_ref()?;
        let preview = self.reader_card(reader)?;
        let LinkPreview::Card(card) = &preview else {
            return None;
        };
        let at = reader.at;
        let [window_w, window_h] = cx.layout_size(super::view::ROOT_KEY)?;
        let [pane_x, top, pane_width, height] = cx
            .window_layout("conversation")
            .unwrap_or([0.0, 0.0, window_w, window_h]);
        let source = cx
            .window_layout(&format!(
                "{}/{}",
                crate::timeline::rows::message_key(at.message),
                link_cards::view::card_key(at)
            ))
            .or_else(|| cx.window_layout(&link_cards::view::card_key(at)))
            .or_else(|| cx.window_layout(&message_part_key(at.message)))
            .unwrap_or([pane_x, top, pane_width, height]);
        let bottom = cx
            .window_layout(crate::composer::COMPOSER_PILL_KEY)
            .map_or(window_h, |r| r[1])
            .min(top + height);
        let pad = look.space(SPACE_LG);
        let (left, width) = horizontal(source, window_w, pad);
        let max_height = (height * READER_HEIGHT_SHARE)
            .min(bottom - top - 2.0 * pad)
            .max(1.0);
        let panel_h = cx
            .layout_size(PANEL)
            .map_or(max_height, |rect| rect[1].min(max_height));
        let y = source[1].min(bottom - pad - panel_h).max(top + pad);
        let bounds = MediaBounds {
            max_width_pt: (width - 2.0 * pad).max(1.0),
            max_height_pt: max_height,
        };
        let style = self.media_style(look, cx.system_reduced_motion());
        let body = reader_body(at, &preview, card, bounds, &style, look);
        let name = card.details.author_name.as_ref().or(card.title.as_ref());
        let label = strings::embed_card_label(
            &link_cards::provider_of(&preview),
            name.map_or("", String::as_str),
        );
        Some(
            col()
                .key(PANEL)
                .w(width)
                .max_h(max_height)
                .pin(Some(left), Some(y), None, None)
                .radius(look.radius(RADIUS_PILL))
                .pill_surface(look)
                .transition(if cx.system_reduced_motion() {
                    rune::Transition::none()
                } else {
                    rune::Transition::scale(0.96).combined(rune::Transition::opacity())
                })
                .role("dialog")
                .label(label)
                .focusable(true)
                .on_key(|shell: &mut Shell, event: &KeyEvent, tx| {
                    if event.is_command('a') && !event.mods.shift && !event.mods.alt {
                        tx.select_all_text("quick-preview-text");
                        return true;
                    }
                    if event.key == Key::Escape {
                        shell.dismiss_reader(tx);
                        return true;
                    }
                    false
                })
                .floating::<Shell>(PressedKeyboard::TakenBySurface)
                .child(toolbar(card, reader, look))
                .child(
                    el().h(PILL_OUTLINE_PT)
                        .w_full()
                        .fill(look.palette.line_subtle)
                        .a11y_hidden(),
                )
                .child(
                    col()
                        .key(format!("reader-body-{}", card.embed))
                        .min_h(0.0)
                        .w_full()
                        .scroll(ScrollSpec {
                            stick_bottom: false,
                        })
                        .child(body),
                ),
        )
    }
}

fn reader_body(
    at: MediaAt,
    preview: &LinkPreview,
    card: &LinkCard,
    bounds: MediaBounds,
    style: &crate::message_media::received::MediaStyle,
    look: &Look,
) -> El {
    let mut body = col()
        .w_full()
        .padding(look.space(SPACE_LG))
        .gap(look.space(SPACE_MD))
        .key("quick-preview-text")
        .selection_group(true)
        .selection_color(look.palette.text_selection);
    if let Some(info) = words::attribution(card, look.palette.line_strong, at, style, look) {
        body = body.child(info);
    }
    if let Some(title) = words::headline(card) {
        body = body.child(
            text(title.to_owned())
                .font(look.font(TYPE_TITLE))
                .color(look.palette.text_primary)
                .wrap_anywhere()
                .w_full()
                .selectable(true),
        );
    }
    if let Some(value) = &card.description {
        body = body.child(words::prose::<Shell>(value, at, look).key("quick-preview-description"));
    }
    if card.details.quote.is_none() && !card.fields.is_empty() {
        body = body.child(link_cards::view::fields(card, true, look));
    }
    if card.details.media_from_quote {
        body = body.children(words::quotation::<Shell>(card, at, true, true, look));
    }
    if card.video.is_some() || card.track.is_some() {
        let mut play = row()
            .w_full()
            .gap(look.space(SPACE_SM))
            .items_center()
            .role("button")
            .key("quick-preview-play")
            .label(strings::video_play())
            .focusable(true)
            .radius(look.radius(RADIUS_CONTROL))
            .hover(look.on_pill(look.palette.surface_hover));
        if let Some((key, _)) = link_cards::picture_key(at.account, preview)
            && let Some(image) = style.view.get(key).and_then(|shown| shown.picture(false))
        {
            let side = crate::design::PLAYER_COVER_PT;
            play = play.child(
                el().size(side, side)
                    .clip_rounded(look.radius(RADIUS_CONTROL))
                    .pixels_fit(image.pixels(), rune::SurfaceFit::Fill),
            );
        }
        let clip = matches!(card.video, Some(papo_sdk_ui::CardVideo::Clip { .. }));
        play = play
            .child(icon(&icons::PLAY, PILL_ICON_PT).color(look.palette.text_primary))
            .child(
                text(strings::video_play())
                    .font(look.font(TYPE_BODY_STRONG))
                    .color(look.palette.text_primary),
            )
            .on_press(move |shell: &mut Shell, tx: &mut Tx| {
                if clip {
                    shell.open_viewer(at, tx);
                } else {
                    shell.dismiss_reader(tx);
                    shell.play_player(at, tx);
                }
            });
        body = body.child(play);
    }
    if !card.pictures.is_empty() {
        body = body.child(link_cards::gallery::photos::<Shell>(
            at, card, bounds, true, style, look,
        ));
    } else if card.video.is_none()
        && card.track.is_none()
        && let Some(picture) = &card.picture
    {
        let shown = link_cards::view::shown_picture(at, preview);
        let base = single_box(media_box(picture.size, bounds), look);
        body = body.child(
            picture_cell::<Shell>(base, at, &shown, MediaFit::Fill, 0, style, look)
                .key("quick-preview-photo"),
        );
    }
    if !card.details.media_from_quote {
        body = body.children(words::quotation::<Shell>(card, at, true, true, look));
    }
    body = body.children(words::footer(card, look));
    body
}

fn horizontal([x, _, w, _]: [f32; 4], window: f32, gap: f32) -> (f32, f32) {
    let right = window - x - w - 2.0 * gap;
    let left = x - 2.0 * gap;
    if right >= READER_MIN_SIDE_PT && right >= left {
        return (x + w + gap, right.min(READER_WIDTH_PT));
    }
    if left >= READER_MIN_SIDE_PT {
        let width = left.min(READER_WIDTH_PT);
        return (x - gap - width, width);
    }
    let width = (window - 2.0 * gap).clamp(1.0, READER_WIDTH_PT);
    (x.min(window - gap - width).max(gap), width)
}

#[cfg(test)]
mod tests {
    //! The room beside a source determines the placement, with an in-pane fallback.
    use super::horizontal;

    #[test]
    fn reader_uses_the_free_side_then_falls_back_over_its_card() {
        assert_eq!(
            horizontal([100.0, 0.0, 400.0, 100.0], 1100.0, 12.0),
            (512.0, 440.0)
        );
        assert_eq!(
            horizontal([650.0, 0.0, 400.0, 100.0], 1100.0, 12.0),
            (198.0, 440.0)
        );
        assert_eq!(
            horizontal([150.0, 0.0, 400.0, 100.0], 720.0, 12.0),
            (150.0, 440.0)
        );
    }
}
