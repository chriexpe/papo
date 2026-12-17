//! Custom fields are a three-column grid, with no clipping in a reader.

use crate::design::{
    CARD_FIELD_COLUMN_GAP_PT, CARD_FIELD_ROW_GAP_PT, CARD_FIELD_VALUE_LINES, CARD_FIELDS_PER_ROW,
    Look, TYPE_CAPTION_MEDIUM, TYPE_SMALL,
};
use papo_sdk_ui::LinkCard;
use rune::{El, col, el, row, text};

/// The fields, three to a row, each its label over its value.
pub(crate) fn fields(card: &LinkCard, full: bool, look: &Look) -> El {
    let mut rows = col().w_full().gap(CARD_FIELD_ROW_GAP_PT);
    for chunk in card.fields.chunks(CARD_FIELDS_PER_ROW) {
        let mut line = row().w_full().gap(CARD_FIELD_COLUMN_GAP_PT).items_start();
        for field in chunk {
            line = line.child(
                col()
                    .grow(1.0)
                    .min_w(0.0)
                    .child(
                        text(field.label.clone())
                            .font(look.font(TYPE_CAPTION_MEDIUM))
                            .color(look.palette.text_muted)
                            .selectable(full)
                            .max_lines(if full { usize::MAX } else { 1 }),
                    )
                    .child(
                        text(field.value.clone())
                            .font(look.font(TYPE_SMALL))
                            .color(look.palette.text_primary)
                            .selectable(full)
                            .max_lines(if full {
                                usize::MAX
                            } else {
                                CARD_FIELD_VALUE_LINES
                            })
                            .w_full(),
                    ),
            );
        }
        // A short last row keeps its columns where the full rows have them.
        for _ in chunk.len()..CARD_FIELDS_PER_ROW {
            line = line.child(el().grow(1.0).min_w(0.0));
        }
        rows = rows.child(line);
    }
    rows
}
