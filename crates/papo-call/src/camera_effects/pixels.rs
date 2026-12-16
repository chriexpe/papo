//! Map camera buffers to packed NV12 in their negotiated matrix and range when supported.
//! GStreamer handles other encodings, planar layouts, padding and resizing in reusable scratch.

use super::Status;
use bgmatte::{Background, Frame, Pipeline, YuvEncoding};
use gstreamer as gst;
use gstreamer_video::{
    VideoColorMatrix, VideoColorRange, VideoConverter, VideoFormat, VideoFrameRef, VideoInfo,
    VideoMeta,
};

pub(super) struct Pixels {
    input: VideoInfo,
    packed: VideoInfo,
    encoding: YuvEncoding,
    conversion: Option<Conversion>,
}

/// A prepared image and the model's RGB input both depend on the NV12 encoding.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) struct PipelineFormat {
    size: (u32, u32),
    encoding: YuvEncoding,
}

impl PipelineFormat {
    pub(super) fn matches(self, pipeline: &Pipeline) -> bool {
        pipeline.size() == self.size && pipeline.encoding() == self.encoding
    }

    pub(super) fn pipeline(self, background: Background) -> Result<Pipeline, Status> {
        Pipeline::with_encoding(self.size.0, self.size.1, background, self.encoding)
            .map_err(|_| Status::Failed)
    }
}

struct Conversion {
    pack: VideoConverter,
    unpack: VideoConverter,
    scratch: gst::Buffer,
}

impl Pixels {
    pub(super) fn new(caps: &gst::CapsRef) -> Option<Self> {
        let input = VideoInfo::from_caps(caps).ok()?;
        if !matches!(input.format(), VideoFormat::Nv12 | VideoFormat::I420)
            || !input.width().is_multiple_of(2)
            || !input.height().is_multiple_of(2)
            || !(64..=1280).contains(&input.width())
            || !(64..=1280).contains(&input.height())
        {
            return None;
        }
        let mut color = input.colorimetry();
        let encoding = match (color.matrix(), color.range()) {
            (VideoColorMatrix::Bt601, VideoColorRange::Range16_235) => YuvEncoding::Bt601Limited,
            (VideoColorMatrix::Bt601, VideoColorRange::Range0_255) => YuvEncoding::Bt601Full,
            (VideoColorMatrix::Bt709, VideoColorRange::Range16_235) => YuvEncoding::Bt709Limited,
            (VideoColorMatrix::Bt709, VideoColorRange::Range0_255) => YuvEncoding::Bt709Full,
            _ => {
                color = "bt601".parse().ok()?;
                YuvEncoding::Bt601Limited
            }
        };
        let packed = VideoInfo::builder(
            VideoFormat::Nv12,
            input.width().next_multiple_of(8),
            input.height().next_multiple_of(8),
        )
        .fps(input.fps())
        .colorimetry(&color)
        .build()
        .ok()?;
        Some(Self {
            input,
            packed,
            encoding,
            conversion: None,
        })
    }

    pub(super) fn format(&self) -> PipelineFormat {
        PipelineFormat {
            size: (self.packed.width(), self.packed.height()),
            encoding: self.encoding,
        }
    }

    #[cfg(test)]
    pub(super) fn uses_scratch(&self) -> bool {
        self.conversion.is_some()
    }

    // Check custom offsets before handing a frame to the native converter, including
    // the last row of each plane. This capture only supports top-down, 4:2:0 frames.
    fn valid_layout(&self, buffer: &gst::BufferRef) -> bool {
        let Some(meta) = buffer.meta::<VideoMeta>() else {
            return buffer.size() >= self.input.size();
        };
        if meta.format() != self.input.format()
            || meta.width() != self.input.width()
            || meta.height() != self.input.height()
            || meta.n_planes() != self.input.n_planes()
        {
            return false;
        }
        let mut end = 0;
        for (plane, (&offset, &stride)) in meta.offset().iter().zip(meta.stride()).enumerate() {
            let Ok(stride) = usize::try_from(stride) else {
                return false;
            };
            let rows = meta.height() as usize >> usize::from(plane != 0);
            let width = meta.width() as usize
                >> usize::from(plane != 0 && meta.format() == VideoFormat::I420);
            if offset < end || stride < width {
                return false;
            }
            end = offset
                .saturating_add(stride.saturating_mul(rows - 1))
                .saturating_add(width);
        }
        end <= buffer.size()
    }

    fn direct(&self, buffer: &gst::BufferRef) -> bool {
        let info = &self.input;
        info.format() == VideoFormat::Nv12
            && info.colorimetry() == self.packed.colorimetry()
            && self.format().size == (info.width(), info.height())
            && buffer.meta::<VideoMeta>().is_none_or(|meta| {
                meta.stride() == self.packed.stride() && meta.offset() == self.packed.offset()
            })
    }

    pub(super) fn apply(
        &mut self,
        buffer: &mut gst::BufferRef,
        process: impl FnOnce(Frame<'_>) -> bool,
    ) -> bool {
        let (width, height) = self.format().size;
        if !self.valid_layout(buffer) {
            return false;
        }
        if self.direct(buffer) {
            return buffer
                .map_writable()
                .is_ok_and(|mut map| process(Frame::nv12(&mut map, width, height)));
        }
        let conversion = match &mut self.conversion {
            Some(conversion) => conversion,
            None => {
                let Some(conversion) = Conversion::new(&self.input, &self.packed) else {
                    return false;
                };
                self.conversion.insert(conversion)
            }
        };
        let Ok(mut original) = VideoFrameRef::from_buffer_ref_writable(buffer, &self.input) else {
            return false;
        };
        let Some(scratch) = conversion.scratch.get_mut() else {
            return false;
        };
        {
            let Ok(mut frame) = VideoFrameRef::from_buffer_ref_writable(scratch, &self.packed)
            else {
                return false;
            };
            conversion.pack.frame_ref(&original, &mut frame);
        }
        {
            let Ok(mut map) = scratch.map_writable() else {
                return false;
            };
            if !process(Frame::nv12(&mut map, width, height)) {
                return false;
            }
        }
        let Ok(frame) = VideoFrameRef::from_buffer_ref_readable(scratch, &self.packed) else {
            return false;
        };
        conversion.unpack.frame_ref(&frame, &mut original);
        true
    }
}

impl Conversion {
    fn new(input: &VideoInfo, packed: &VideoInfo) -> Option<Self> {
        // Only the fallback needs a full-frame color conversion.
        let mut config = gstreamer_video::VideoConverterConfig::new();
        if !cfg!(target_os = "android") && input.colorimetry() != packed.colorimetry() {
            config.set_threads(4);
        }
        Some(Self {
            pack: VideoConverter::new(input, packed, Some(config.clone())).ok()?,
            unpack: VideoConverter::new(packed, input, Some(config)).ok()?,
            scratch: gst::Buffer::with_size(packed.size()).ok()?,
        })
    }
}

/// A fresh neutral picture keeps the encoder's first-frame watchdog alive during failure.
/// Only timing crosses from the original. No camera memory or metadata is shared.
pub(super) fn black(pad: &gst::Pad, buffer: &mut gst::Buffer) -> Option<()> {
    use gst::prelude::*;
    let caps = pad.current_caps()?;
    let info = VideoInfo::from_caps(&caps).ok()?;
    if !matches!(info.format(), VideoFormat::Nv12 | VideoFormat::I420)
        || info.width() > 1280
        || info.height() > 1280
    {
        return None;
    }
    let y = if info.colorimetry().range() == VideoColorRange::Range0_255 {
        0
    } else {
        16
    };
    let mut blank = gst::Buffer::with_size(info.size()).ok()?;
    {
        let frame = blank.get_mut()?;
        buffer
            .copy_into(frame, gst::BufferCopyFlags::TIMESTAMPS, ..)
            .ok()?;
        let mut data = frame.map_writable().ok()?;
        data.fill(128);
        data.get_mut(..*info.offset().get(1)?)?.fill(y);
    }
    *buffer = blank;
    Some(())
}
