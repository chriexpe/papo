//! A frame that a screen's host hands over, as `GStreamer` takes it: its rows where `GStreamer`
//! expects them, turned upright on the way. The host says how its capture API laid the frame out;
//! where the frame goes, and when, is `screen_frames`'s.

use crate::{
    ColourMatrix, ColourRange, Nv12Planes, VideoRotation,
    pixel_rotation::{turn_into, turned_size},
    video_pixels::Plane,
};
use gstreamer as gst;
use gstreamer_video::{
    VideoColorMatrix, VideoColorPrimaries, VideoColorRange, VideoColorimetry, VideoFormat,
    VideoInfo, VideoTransferFunction,
};

/// How long each frame is said to last: one frame at the most the call sends a second.
/// `videorate` needs a duration on every buffer (GStreamer 1.24 aborts on one without), and a
/// pushed frame has no rate of its own.
const FRAME_DURATION: gst::ClockTime = gst::ClockTime::from_nseconds(1_000_000_000 / 30);

/// Between black and white in the limited range.
const LUMA_SPAN: u16 = 219;
/// Between the two ends of a colour in the limited range.
const CHROMA_SPAN: u16 = 224;

/// A frame as the host has it: packed rows of BGRA, `bytes_per_row` apart (at least
/// `width * 4`; a capture API pads its rows).
#[derive(Clone, Copy, Debug)]
pub struct BgraFrame<'a> {
    pub width: u32,
    pub height: u32,
    pub bytes_per_row: usize,
    pub pixels: &'a [u8],
}

/// A frame laid out as [`BgraFrame`], its pixels in RGBA order (Android's `RGBA_8888`).
#[derive(Clone, Copy, Debug)]
pub struct RgbaFrame<'a> {
    pub width: u32,
    pub height: u32,
    pub bytes_per_row: usize,
    pub pixels: &'a [u8],
}

/// `frame`, whose four bytes a pixel are in the order of `format`; `None` when its sizes are empty
/// or don't fit its pixels.
pub(crate) fn four_byte_sample(
    frame: BgraFrame<'_>,
    format: VideoFormat,
    rotation: VideoRotation,
) -> Option<gst::Sample> {
    let size_px = [frame.width, frame.height];
    let [width, height] = usable_size(size_px)?;
    let stride = i32::try_from(frame.bytes_per_row).ok()?;
    let plane = Plane::new(frame.pixels, stride, width.checked_mul(4)?, height).ok()?;
    let pixels = Part {
        plane,
        cell_bytes: 4,
        limited_span: None,
    };
    laid_out(format, size_px, &[pixels], None, rotation)
}

/// `frame` in the colours of its matrix, its levels in the limited range: nothing tells whoever
/// receives a call of another one. `None` when its sizes are empty or don't fit its planes.
pub(crate) fn nv12_sample(frame: &Nv12Planes<'_>, rotation: VideoRotation) -> Option<gst::Sample> {
    usable_size(frame.size_px)?;
    let [luma, chroma] = frame.checked().ok()?;
    let is_full = frame.colour.range == ColourRange::Full;
    let parts = [
        Part {
            plane: luma,
            cell_bytes: 1,
            limited_span: is_full.then_some(LUMA_SPAN),
        },
        Part {
            plane: chroma,
            cell_bytes: 2,
            limited_span: is_full.then_some(CHROMA_SPAN),
        },
    ];
    laid_out(
        VideoFormat::Nv12,
        frame.size_px,
        &parts,
        colorimetry(frame.colour.matrix),
        rotation,
    )
}

fn usable_size([width, height]: [u32; 2]) -> Option<[usize; 2]> {
    (width > 0 && height > 0).then_some([width as usize, height as usize])
}

/// One plane of a frame, and what happens to it.
struct Part<'a> {
    plane: Plane<'a>,
    /// What stays together when it is turned: a pixel, or a pair of colours.
    cell_bytes: usize,
    /// How far apart its lowest and its highest level get, for one in the full range.
    limited_span: Option<u16>,
}

fn laid_out(
    format: VideoFormat,
    size_px: [u32; 2],
    parts: &[Part<'_>],
    colorimetry: Option<VideoColorimetry>,
    rotation: VideoRotation,
) -> Option<gst::Sample> {
    let [width, height] = turned_size(size_px, rotation);
    let info = VideoInfo::builder(format, width, height).build().ok()?;
    let mut bytes = vec![0; info.size()];
    for (index, part) in parts.iter().enumerate() {
        let offset = *info.offset().get(index)?;
        let stride = usize::try_from(*info.stride().get(index)?).ok()?;
        let to = bytes.get_mut(offset..)?;
        turn_into(&part.plane, part.cell_bytes, rotation, to, stride);
        if let Some(span) = part.limited_span {
            // The part after this one is not written yet.
            limit(to, span);
        }
    }
    let mut buffer = gst::Buffer::from_mut_slice(bytes);
    buffer.get_mut()?.set_duration(FRAME_DURATION);
    let caps = gst::Caps::builder("video/x-raw")
        .field("format", format.to_str())
        .field("width", i32::try_from(width).ok()?)
        .field("height", i32::try_from(height).ok()?)
        .field("framerate", gst::Fraction::new(0, 1))
        .field("pixel-aspect-ratio", gst::Fraction::new(1, 1))
        .field_if_some(
            "colorimetry",
            colorimetry.map(|colorimetry| colorimetry.to_string()),
        )
        .build();
    Some(gst::Sample::builder().buffer(&buffer).caps(&caps).build())
}

/// Levels from 0 to 255 to those from 16 on that span `span`.
fn limit(levels: &mut [u8], span: u16) {
    for level in levels {
        // At most 16 + 224.
        *level = (16 + (u16::from(*level) * span + 127) / 255) as u8;
    }
}

/// `None` leaves it to `GStreamer`, which goes by the size.
fn colorimetry(matrix: ColourMatrix) -> Option<VideoColorimetry> {
    let matrix = match matrix {
        ColourMatrix::Bt601 => VideoColorMatrix::Bt601,
        ColourMatrix::Bt709 => VideoColorMatrix::Bt709,
        ColourMatrix::Bt2020 => VideoColorMatrix::Bt2020,
        ColourMatrix::Unknown => return None,
    };
    // A screen's own curve and primaries differ little from these, and no encoder of a call
    // carries them.
    Some(VideoColorimetry::new(
        VideoColorRange::Range16_235,
        matrix,
        VideoTransferFunction::Bt709,
        VideoColorPrimaries::Bt709,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{ColourTransfer, VideoColour};

    fn frame(width: u32, height: u32, bytes_per_row: usize, pixels: &[u8]) -> BgraFrame<'_> {
        BgraFrame {
            width,
            height,
            bytes_per_row,
            pixels,
        }
    }

    fn bgra(frame: BgraFrame<'_>, rotation: VideoRotation) -> Option<gst::Sample> {
        crate::init_gstreamer().unwrap();
        four_byte_sample(frame, VideoFormat::Bgra, rotation)
    }

    fn bytes(sample: &gst::Sample) -> Vec<u8> {
        let buffer = sample.buffer().unwrap();
        buffer.map_readable().unwrap().as_slice().to_vec()
    }

    fn field<T: for<'a> gst::glib::value::FromValue<'a> + 'static>(
        sample: &gst::Sample,
        name: &str,
    ) -> T {
        sample
            .caps()
            .unwrap()
            .structure(0)
            .unwrap()
            .get(name)
            .unwrap()
    }

    #[test]
    fn padded_rows_are_packed_and_sizes_that_dont_fit_are_refused() {
        // Two rows of one pixel, each padded to 8 bytes.
        let pixels = [1, 2, 3, 4, 0, 0, 0, 0, 5, 6, 7, 8];
        let upright = VideoRotation::Upright;
        let packed = bgra(frame(1, 2, 8, &pixels), upright).unwrap();
        assert_eq!(bytes(&packed), [1, 2, 3, 4, 5, 6, 7, 8]);
        assert!(
            bgra(frame(1, 2, 8, &pixels[..11]), upright).is_none(),
            "short"
        );
        assert!(
            bgra(frame(2, 1, 4, &pixels), upright).is_none(),
            "rows narrower than the width"
        );
        assert!(bgra(frame(0, 2, 8, &pixels), upright).is_none(), "empty");
        assert!(bgra(frame(1, 0, 8, &pixels), upright).is_none(), "empty");
    }

    #[test]
    fn a_screen_on_its_side_is_turned_upright_with_its_size() {
        // Two pixels beside each other.
        let pixels = [1, 1, 1, 1, 2, 2, 2, 2];
        let turned = |rotation| bgra(frame(2, 1, 8, &pixels), rotation).unwrap();
        let right = turned(VideoRotation::Right);
        assert_eq!(bytes(&right), pixels, "the left one is on top");
        assert_eq!(
            (
                field::<i32>(&right, "width"),
                field::<i32>(&right, "height")
            ),
            (1, 2)
        );
        assert_eq!(
            bytes(&turned(VideoRotation::Left)),
            [2, 2, 2, 2, 1, 1, 1, 1]
        );
    }

    #[test]
    fn two_planes_go_where_gstreamer_looks_for_them_and_keep_their_colours() {
        crate::init_gstreamer().unwrap();
        // Two rows of two and one of colours, each padded to three bytes.
        let planes = Nv12Planes {
            size_px: [2, 2],
            planes: [&[1, 2, 0, 3, 4, 0], &[90, 91, 0]],
            strides: [3, 3],
            colour: VideoColour {
                matrix: ColourMatrix::Bt709,
                range: ColourRange::Limited,
                transfer: ColourTransfer::Other,
            },
        };
        let upright = nv12_sample(&planes, VideoRotation::Upright).unwrap();
        // GStreamer's rows are a multiple of four bytes long.
        assert_eq!(bytes(&upright), [1, 2, 0, 0, 3, 4, 0, 0, 90, 91, 0, 0]);
        let stated = VideoColour::from_caps_string(&field::<String>(&upright, "colorimetry"));
        assert_eq!(
            (stated.matrix, stated.range),
            (ColourMatrix::Bt709, ColourRange::Limited)
        );
        let right = nv12_sample(&planes, VideoRotation::Right).unwrap();
        assert_eq!(bytes(&right), [3, 1, 0, 0, 4, 2, 0, 0, 90, 91, 0, 0]);
        let short = Nv12Planes {
            strides: [3, 1],
            ..planes
        };
        assert!(nv12_sample(&short, VideoRotation::Upright).is_none());
    }

    #[test]
    fn the_full_range_is_narrowed_to_what_a_call_reckons_with() {
        crate::init_gstreamer().unwrap();
        let planes = Nv12Planes {
            size_px: [4, 1],
            planes: [&[0, 255, 128, 1], &[128, 128, 0, 255]],
            strides: [4, 4],
            colour: VideoColour {
                matrix: ColourMatrix::Bt709,
                range: ColourRange::Full,
                transfer: ColourTransfer::Other,
            },
        };
        let sample = nv12_sample(&planes, VideoRotation::Upright).unwrap();
        // GStreamer keeps an even number of rows.
        let all = bytes(&sample);
        assert_eq!(all[..4], [16, 235, 126, 17]);
        assert_eq!(all[all.len() - 4..], [128, 128, 16, 240]);
        let stated = VideoColour::from_caps_string(&field::<String>(&sample, "colorimetry"));
        assert_eq!(stated.range, ColourRange::Limited);
    }
}
