//! The desktop's side of a call's tile layout: the room tiles go in, in points, and the SDK's
//! layout (`papo_sdk::call_layout`, `docs/design.md` §17.2: tiles take their picture's shape, in
//! balanced rows as large as the room allows) run at the desktop's gap. Every presentation of a
//! call's videos lays them out through it (the stage's grid; spotlight, the floating video and
//! the call viewer), so a picture keeps its shape everywhere, and as Android lays it out.

pub(crate) use papo_sdk::call_layout::{Layout, NO_PICTURE_ASPECT, tile_aspect};

use crate::design::TILE_GAP_PT;

/// The room tiles are laid out in, in points.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Room {
    pub(crate) width_pt: f32,
    pub(crate) height_pt: f32,
}

impl Room {
    /// This room for the SDK's layout, tiles [`TILE_GAP_PT`] apart.
    fn tiles(self) -> papo_sdk::call_layout::Room {
        papo_sdk::call_layout::Room {
            width: self.width_pt,
            height: self.height_pt,
            gap: TILE_GAP_PT,
        }
    }
}

/// Tiles of `aspects` laid out in `room` (`papo_sdk::call_layout::layout`), in points.
pub(crate) fn layout(aspects: &[f32], room: Room) -> Layout {
    papo_sdk::call_layout::layout(aspects, room.tiles())
}

/// Where each tile of `aspects` goes in `room` once laid out as `laid`: `[x, y, width, height]`
/// in points from the room's top left.
pub(crate) fn places(laid: &Layout, aspects: &[f32], room: Room) -> Vec<[f32; 4]> {
    laid.places(aspects, room.tiles())
}
