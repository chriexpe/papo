//! One camera frame, from Camera2's `YUV_420_888` planes into the upright I420 the call's
//! capture takes: each plane read through its row and pixel strides (Camera2 may hand out
//! planar, NV12 or NV21 layouts, all as three planes) and turned clockwise by the frame's
//! rotation. Pure: it knows no JNI and no `GStreamer`, and refuses planes too short for the
//! sizes they claim instead of reading past them.

/// A clockwise turn that makes a sensor frame upright on the screen.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Rotation {
    Upright,
    Quarter,
    Half,
    ThreeQuarters,
}

impl Rotation {
    /// The turn of `degrees` (0, 90, 180 or 270); `None` for anything else.
    pub(crate) const fn from_degrees(degrees: i32) -> Option<Self> {
        match degrees {
            0 => Some(Self::Upright),
            90 => Some(Self::Quarter),
            180 => Some(Self::Half),
            270 => Some(Self::ThreeQuarters),
            _ => None,
        }
    }

    /// A frame `width` × `height` once turned.
    pub(crate) const fn turned(self, width: usize, height: usize) -> (usize, usize) {
        match self {
            Self::Upright | Self::Half => (width, height),
            Self::Quarter | Self::ThreeQuarters => (height, width),
        }
    }

    /// The source pixel that lands at `(x, y)` of the turned frame, for a source `width` ×
    /// `height`.
    const fn source_of(self, x: usize, y: usize, width: usize, height: usize) -> (usize, usize) {
        match self {
            Self::Upright => (x, y),
            Self::Quarter => (y, height - 1 - x),
            Self::Half => (width - 1 - x, height - 1 - y),
            Self::ThreeQuarters => (width - 1 - y, x),
        }
    }
}

/// One plane as Camera2 hands it: its bytes, the bytes between rows and between pixels.
#[derive(Clone, Copy)]
pub(crate) struct Plane<'a> {
    pub(crate) bytes: &'a [u8],
    pub(crate) row_stride: usize,
    pub(crate) pixel_stride: usize,
}

/// A `YUV_420_888` frame `width` × `height` (both even): full-size luma, half-size chroma.
pub(crate) struct Yuv420<'a> {
    pub(crate) width: usize,
    pub(crate) height: usize,
    pub(crate) y: Plane<'a>,
    pub(crate) u: Plane<'a>,
    pub(crate) v: Plane<'a>,
}

/// Why a frame can't be repacked.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum FrameError {
    /// Odd or zero sides, or a zero stride.
    Shape,
    /// A plane shorter than its sizes and strides need.
    ShortPlane,
    /// The output isn't the I420 size of the turned frame.
    Output,
}

/// The bytes of an I420 frame `width` × `height` (both even).
pub(crate) const fn i420_bytes(width: usize, height: usize) -> usize {
    width * height + 2 * (width / 2) * (height / 2)
}

/// Writes `frame`, turned by `rotation`, into `out` as I420 (Y, then U, then V, tightly packed).
pub(crate) fn write_i420(
    frame: &Yuv420<'_>,
    rotation: Rotation,
    out: &mut [u8],
) -> Result<(), FrameError> {
    let (width, height) = (frame.width, frame.height);
    if width == 0 || height == 0 || width % 2 != 0 || height % 2 != 0 {
        return Err(FrameError::Shape);
    }
    if out.len() != i420_bytes(width, height) {
        return Err(FrameError::Output);
    }
    let (chroma_width, chroma_height) = (width / 2, height / 2);
    check(frame.y, width, height)?;
    check(frame.u, chroma_width, chroma_height)?;
    check(frame.v, chroma_width, chroma_height)?;
    let (luma, chroma) = out.split_at_mut(width * height);
    let (u_out, v_out) = chroma.split_at_mut(chroma_width * chroma_height);
    copy_plane(frame.y, width, height, rotation, luma);
    copy_plane(frame.u, chroma_width, chroma_height, rotation, u_out);
    copy_plane(frame.v, chroma_width, chroma_height, rotation, v_out);
    Ok(())
}

/// Whether `plane` holds every pixel of a `width` × `height` plane.
fn check(plane: Plane<'_>, width: usize, height: usize) -> Result<(), FrameError> {
    if plane.row_stride == 0 || plane.pixel_stride == 0 {
        return Err(FrameError::Shape);
    }
    let last = (height - 1)
        .checked_mul(plane.row_stride)
        .and_then(|rows| rows.checked_add((width - 1).checked_mul(plane.pixel_stride)?))
        .ok_or(FrameError::ShortPlane)?;
    if last < plane.bytes.len() {
        Ok(())
    } else {
        Err(FrameError::ShortPlane)
    }
}

/// Copies a checked `width` × `height` plane, turned, into `out` (tightly packed). Each output
/// row is one walk through the source: from the pixel that lands first, a fixed step on.
fn copy_plane(plane: Plane<'_>, width: usize, height: usize, rotation: Rotation, out: &mut [u8]) {
    let (out_width, _) = rotation.turned(width, height);
    if rotation == Rotation::Upright && plane.pixel_stride == 1 {
        // The common case, row by row.
        for (row, line) in out.chunks_exact_mut(width).enumerate() {
            let start = row * plane.row_stride;
            line.copy_from_slice(&plane.bytes[start..start + width]);
        }
        return;
    }
    let (row_stride, pixel_stride) = (plane.row_stride, plane.pixel_stride);
    for (y, line) in out.chunks_exact_mut(out_width).enumerate() {
        // Where the row's first pixel comes from, and the source step to each next one.
        let (source_x, source_y) = rotation.source_of(0, y, width, height);
        let mut at = source_y * row_stride + source_x * pixel_stride;
        for pixel in line {
            *pixel = plane.bytes[at];
            // Checked planes keep every step in bounds; the last one is never read.
            at = match rotation {
                Rotation::Upright => at.wrapping_add(pixel_stride),
                Rotation::Quarter => at.wrapping_sub(row_stride),
                Rotation::Half => at.wrapping_sub(pixel_stride),
                Rotation::ThreeQuarters => at.wrapping_add(row_stride),
            };
        }
    }
}

#[cfg(test)]
mod tests;
