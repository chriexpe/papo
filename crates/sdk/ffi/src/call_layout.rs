//! The SDK's call tile layout for a foreign client (`sdk::call_layout`): each tile's shape from its
//! picture, and where the tiles go in a room, so every platform lays a call out alike. Sizes are
//! in the caller's unit (dp on Android), the gap included.

use papo_sdk_ui::sdk::call_layout::{self, Room};

/// Where one tile goes: from the room's top left, in the caller's unit.
#[derive(Clone, Copy, Debug, PartialEq, uniffi::Record)]
pub struct FfiTilePlace {
    /// Its left edge.
    pub x: f32,
    /// Its top edge.
    pub y: f32,
    /// Its width.
    pub width: f32,
    /// Its height.
    pub height: f32,
}

/// Tiles laid out in a room.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct FfiCallTileLayout {
    /// Each tile's place, in the order of the aspects given.
    pub places: Vec<FfiTilePlace>,
    /// How many tiles each row holds, top to bottom; the tiles fill the rows in order.
    pub row_counts: Vec<u32>,
    /// The height every row has.
    pub row_height: f32,
}

/// The aspect (width / height) a tile takes for a picture of `picture` (width / height), or for
/// none (camera off, no frame yet): square for none, otherwise kept between 9 : 16 and 21 : 9 in
/// steps of 1/32.
#[uniffi::export]
#[must_use]
pub fn call_tile_aspect(picture: Option<f32>) -> f32 {
    call_layout::tile_aspect(picture)
}

/// Tiles of `aspects` (each a [`call_tile_aspect`]) laid out in a room of `width` × `height`,
/// `gap` apart: the number of rows that makes them largest, rows centred in the room and each
/// row's tiles centred on it. An aspect that isn't one is taken as [`call_tile_aspect`] takes a
/// picture, so no input misplaces the rest.
#[uniffi::export]
#[must_use]
pub fn call_tile_layout(aspects: Vec<f32>, width: f32, height: f32, gap: f32) -> FfiCallTileLayout {
    let aspects: Vec<f32> = aspects
        .into_iter()
        .map(|aspect| call_layout::tile_aspect(Some(aspect)))
        .collect();
    let room = Room {
        width: width.max(0.0),
        height: height.max(0.0),
        gap: gap.max(0.0),
    };
    let laid = call_layout::layout(&aspects, room);
    let places = laid
        .places(&aspects, room)
        .into_iter()
        .map(|[x, y, width, height]| FfiTilePlace {
            x,
            y,
            width,
            height,
        })
        .collect();
    let row_counts = laid
        .rows
        .iter()
        .map(|row| u32::try_from(row.len()).unwrap_or(u32::MAX))
        .collect();
    FfiCallTileLayout {
        places,
        row_counts,
        row_height: laid.height,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn four_wide_pictures_go_two_by_two_and_a_bad_aspect_is_taken_as_a_picture() {
        let wide = call_tile_aspect(Some(16.0 / 9.0));
        let laid = call_tile_layout(vec![wide; 4], 800.0, 460.0, 8.0);
        assert_eq!(laid.row_counts, [2, 2]);
        assert_eq!(laid.places.len(), 4);
        let odd = call_tile_layout(vec![f32::NAN, -1.0, wide], 800.0, 460.0, 8.0);
        assert_eq!(odd.places.len(), 3);
        assert!(
            odd.places
                .iter()
                .all(|place| place.width > 0.0 && place.height > 0.0)
        );
    }
}
