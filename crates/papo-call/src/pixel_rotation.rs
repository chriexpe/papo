//! Quarter turns of pixels in memory: where each one goes, and a whole plane turned into another.

use crate::video_pixels::Plane;

/// Clockwise rotation from source orientation to presentation orientation.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum VideoRotation {
    /// Preserve source orientation.
    #[default]
    Upright,
    /// Rotate clockwise by one quarter turn.
    Right,
    /// Rotate by two quarter turns.
    Down,
    /// Rotate clockwise by three quarter turns.
    Left,
}

/// Width and height after `rotation`.
pub(crate) fn turned_size<T>([width, height]: [T; 2], rotation: VideoRotation) -> [T; 2] {
    match rotation {
        VideoRotation::Upright | VideoRotation::Down => [width, height],
        VideoRotation::Right | VideoRotation::Left => [height, width],
    }
}

/// The column and row where `rotation` puts what is at `col` and `row` of a plane of
/// `width` by `height`.
pub(crate) fn turned_place(
    [col, row]: [usize; 2],
    [width, height]: [usize; 2],
    rotation: VideoRotation,
) -> [usize; 2] {
    match rotation {
        VideoRotation::Upright => [col, row],
        VideoRotation::Right => [height - row - 1, col],
        VideoRotation::Down => [width - col - 1, height - row - 1],
        VideoRotation::Left => [row, width - col - 1],
    }
}

/// Writes `from` turned into `to`, whose rows are `to_stride` bytes apart. Every `cell_bytes`
/// bytes of a row stay together.
///
/// # Panics
/// When `to` has no room for the turned rows, or a row isn't whole cells.
pub(crate) fn turn_into(
    from: &Plane<'_>,
    cell_bytes: usize,
    rotation: VideoRotation,
    to: &mut [u8],
    to_stride: usize,
) {
    if rotation == VideoRotation::Upright {
        for row in 0..from.rows {
            let start = row * to_stride;
            to[start..start + from.row_bytes].copy_from_slice(from.row(row));
        }
        return;
    }
    // Copies of a known length are far cheaper, and a frame has millions.
    match cell_bytes {
        1 => turn_cells::<1>(from, rotation, to, to_stride),
        2 => turn_cells::<2>(from, rotation, to, to_stride),
        4 => turn_cells::<4>(from, rotation, to, to_stride),
        _ => unreachable!("no plane has cells of {cell_bytes} bytes"),
    }
}

fn turn_cells<const CELL_BYTES: usize>(
    from: &Plane<'_>,
    rotation: VideoRotation,
    to: &mut [u8],
    to_stride: usize,
) {
    let size = [from.row_bytes / CELL_BYTES, from.rows];
    for row in 0..from.rows {
        let (cells, _) = from.row(row).as_chunks::<CELL_BYTES>();
        for (col, cell) in cells.iter().enumerate() {
            let [x, y] = turned_place([col, row], size, rotation);
            let start = y * to_stride + x * CELL_BYTES;
            to[start..start + CELL_BYTES].copy_from_slice(cell);
        }
    }
}
