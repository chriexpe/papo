//! One local background pass on the capture queue's streaming thread, before rate conversion.
//! This probe owns no call controls, network queue or encoder. Never pass a failed frame.

pub(crate) mod delivery;
mod pixels;
mod preparation;
mod selfie;

use bgmatte::{Background, BackgroundImage, Level, LevelController, ModelShape, Pipeline, Quality};
use gst::prelude::*;
use gstreamer as gst;
use papo_sdk::{
    CameraBackground, CameraEffectCapture, CameraEffectQuality, CameraEffectState,
    CameraEffectStatus as Status,
};
use pixels::Pixels;
use selfie::Selfie;
use std::{
    panic::{AssertUnwindSafe, catch_unwind},
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

const MAX_FRAME_GAP: Duration = Duration::from_millis(250);

/// The existing leaky queue upstream bounds backpressure. Returning Drop also covers an
/// unexpected buffer list, which must never bypass processing.
pub(super) fn install(element: &gst::Element, capture: Arc<CameraEffectCapture>) -> Result<(), ()> {
    delivery::register();
    let pad = element.static_pad("sink").ok_or(())?;
    // Pad callbacks are Fn + Sync. Only the streaming thread uses this slot, and the
    // expensive part runs with the processor moved out of it.
    let slot = Mutex::new(Processor::default());
    pad.add_probe(
        gst::PadProbeType::BUFFER | gst::PadProbeType::BUFFER_LIST,
        move |pad, info| {
            let Some(state) = capture.current() else {
                return gst::PadProbeReturn::Drop;
            };
            let mut processor = std::mem::take(
                &mut *slot
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner),
            );
            let result = catch_unwind(AssertUnwindSafe(|| {
                if matches!(state.background, CameraBackground::Off) {
                    processor.clear();
                    return Ok(Status::Idle);
                }
                let buffer = info.buffer_mut().ok_or(Status::Failed)?;
                let caps = pad.current_caps().ok_or(Status::Failed)?;
                #[cfg(test)]
                let sample = tests::benchmark::start(buffer);
                let result = processor.frame(&state, &caps, buffer);
                #[cfg(test)]
                tests::benchmark::finish(sample, buffer, result.is_ok());
                result
            }));
            let result = match result {
                Ok(result) => {
                    *slot
                        .lock()
                        .unwrap_or_else(std::sync::PoisonError::into_inner) = processor;
                    result
                }
                Err(_) => Err(Status::Failed),
            };
            let status = *result.as_ref().unwrap_or_else(|status| status);
            if state.status != status {
                capture.report(state.revision(), status);
            }
            let safe = result.is_ok()
                || info
                    .buffer_mut()
                    .and_then(|buffer| pixels::black(pad, buffer))
                    .is_some();
            if !safe || !capture.accepts(state.revision()) {
                return gst::PadProbeReturn::Drop;
            }
            if matches!(state.background, CameraBackground::Off)
                || info.buffer_mut().is_some_and(|buffer| {
                    delivery::mark(buffer.make_mut(), &capture, state.revision())
                })
            {
                gst::PadProbeReturn::Ok
            } else {
                gst::PadProbeReturn::Drop
            }
        },
    )
    .ok_or(())?;
    Ok(())
}

#[derive(Default)]
struct Processor {
    active: Option<Box<Active>>,
    preparation: preparation::Preparation,
}

struct Active {
    revision: u64,
    caps: gst::Caps,
    pixels: Pixels,
    pipeline: Option<Pipeline>,
    selected: CameraBackground,
    model: Selfie,
    policy: CameraEffectQuality,
    quality: LevelController,
    last: Option<Duration>,
}

impl Processor {
    fn frame(
        &mut self,
        state: &CameraEffectState,
        caps: &gst::Caps,
        buffer: &mut gst::Buffer,
    ) -> Result<Status, Status> {
        let result = self.try_frame(state, caps, buffer);
        if let Err(status) = result
            && status != Status::Loading
        {
            // A terminal error may have partially written a mask. A retry starts clean.
            self.clear();
        }
        result
    }

    fn clear(&mut self) {
        self.active = None;
        self.preparation.cancel();
    }

    fn try_frame(
        &mut self,
        state: &CameraEffectState,
        caps: &gst::Caps,
        buffer: &mut gst::Buffer,
    ) -> Result<Status, Status> {
        if matches!(state.status, Status::InvalidImage | Status::Failed) {
            return Err(state.status);
        }
        let time = Duration::from_nanos(buffer.pts().ok_or(Status::Failed)?.nseconds());
        let active = match &mut self.active {
            Some(active) => active,
            None => self.active.insert(Box::new(Active::new(state, caps)?)),
        };
        if active.revision != state.revision() || buffer.flags().contains(gst::BufferFlags::DISCONT)
        {
            // Keep the reset pending if this frame only starts photo preparation.
            active.last = None;
            active.revision = state.revision();
        }
        active.configure(state, caps, &mut self.preparation)?;
        active.process(time, buffer)
    }
}

fn controller(policy: CameraEffectQuality) -> LevelController {
    let quality = match policy {
        CameraEffectQuality::Light => Quality::Light,
        CameraEffectQuality::Full => Quality::Best,
        _ => Quality::Auto,
    };
    // Light is the SDK default on Android. Explicit Auto measures headroom on both
    // platforms. Neither host currently supplies a live power-state signal.
    LevelController::new(
        quality,
        crate::camera_capture::FRAMES_PER_SECOND as u32,
        false,
    )
}

fn same_selection(a: &CameraBackground, b: &CameraBackground) -> bool {
    use CameraBackground::{Blur, Custom, Dusk, Hills};
    match (a, b) {
        (Hills, Hills) | (Dusk, Dusk) => true,
        (Blur(a), Blur(b)) => a == b,
        (Custom(a), Custom(b)) => Arc::ptr_eq(a, b),
        _ => false,
    }
}

impl Active {
    fn new(state: &CameraEffectState, caps: &gst::Caps) -> Result<Self, Status> {
        let pixels = Pixels::new(caps).ok_or(Status::Failed)?;
        let quality = controller(state.quality);
        let model = Selfie::new(shape(quality.level())).map_err(|_| Status::Failed)?;
        Ok(Self {
            revision: state.revision(),
            caps: caps.clone(),
            pixels,
            pipeline: None,
            selected: CameraBackground::Off,
            model,
            policy: state.quality,
            quality,
            last: None,
        })
    }

    fn configure(
        &mut self,
        state: &CameraEffectState,
        caps: &gst::Caps,
        preparation: &mut preparation::Preparation,
    ) -> Result<(), Status> {
        if self.policy != state.quality {
            self.policy = state.quality;
            self.quality = controller(state.quality);
        }
        if self.caps != *caps {
            self.pixels = Pixels::new(caps).ok_or(Status::Failed)?;
            self.caps = caps.clone();
            self.last = None;
        }
        let size = self.pixels.size();
        let same = same_selection(&self.selected, &state.background);
        if same && self.pipeline.as_ref().is_some_and(|p| p.size() == size) {
            return Ok(());
        }
        if let CameraBackground::Blur(strength) = state.background {
            preparation.cancel();
            let blur = Background::Blur { strength };
            if let Some(pipeline) = self.pipeline.as_mut().filter(|p| p.size() == size) {
                pipeline.set_background(blur);
            } else {
                self.pipeline =
                    Some(Pipeline::new(size.0, size.1, blur).map_err(|_| Status::Failed)?);
            }
        } else {
            preparation.photo(state, size, &mut self.pipeline, same)?;
        }
        self.selected = state.background.clone();
        Ok(())
    }

    fn process(&mut self, time: Duration, buffer: &mut gst::Buffer) -> Result<Status, Status> {
        let pipeline = self.pipeline.as_mut().ok_or(Status::Failed)?;
        let level = self.quality.level();
        self.model
            .set_shape(shape(level))
            .map_err(|_| Status::Failed)?;
        if pipeline.level() != level {
            pipeline.set_level(level);
        } else if self
            .last
            .is_none_or(|last| time <= last || time - last > MAX_FRAME_GAP)
        {
            reset_history(pipeline);
        }
        let start = Instant::now();
        if !self.pixels.apply(buffer.make_mut(), |frame| {
            pipeline.process(frame, time, &mut self.model).is_ok()
        }) {
            return Err(Status::Failed);
        }
        self.last = Some(time);
        self.quality.record(Instant::now(), start.elapsed(), false);
        Ok(match level {
            Level::Full => Status::Full,
            Level::Light => Status::Light,
        })
    }
}

fn reset_history(pipeline: &mut Pipeline) {
    // bgmatte 0.1 exposes a history and inference timer reset only on a level
    // change. Restore the level before processing so the model, prepared image
    // and scratch buffers stay warm even on cameras delivering 3 fps.
    let level = pipeline.level();
    pipeline.set_level(match level {
        Level::Full => Level::Light,
        Level::Light => Level::Full,
    });
    pipeline.set_level(level);
}

fn shape(level: Level) -> ModelShape {
    match level {
        Level::Full => ModelShape::Square,
        Level::Light => ModelShape::Landscape,
    }
}

/// A 16:9 preview decoded with the same orientation, formats and limits as live video.
/// Run on a blocking worker. Invalid images and non-image modes have no thumbnail.
#[must_use]
pub fn camera_background_thumbnail(background: &CameraBackground) -> Option<image::RgbaImage> {
    let photo = decode_background(background).ok()?;
    // Crop before resizing so a very narrow source cannot create a huge intermediate.
    let (w, h) = (photo.width(), photo.height());
    let crop_w = w.min((h * 16 + 4) / 9).max(1);
    let crop_h = h.min((w * 9 + 8) / 16).max(1);
    let cropped = photo.crop_imm((w - crop_w) / 2, (h - crop_h) / 2, crop_w, crop_h);
    Some(
        cropped
            .resize_exact(192, 108, image::imageops::FilterType::Triangle)
            .into_rgba8(),
    )
}

fn decode_background(background: &CameraBackground) -> Result<image::DynamicImage, Status> {
    use image::{ImageDecoder, ImageReader, Limits};
    use std::io::Cursor;
    let data: &[u8] = match background {
        CameraBackground::Hills => include_bytes!("../backgrounds/hills.jpg"),
        CameraBackground::Dusk => include_bytes!("../backgrounds/dusk.jpg"),
        CameraBackground::Custom(bytes) => bytes,
        _ => return Err(Status::Failed),
    };
    let mut reader = ImageReader::new(Cursor::new(data))
        .with_guessed_format()
        .map_err(|_| Status::InvalidImage)?;
    if !matches!(
        reader.format(),
        Some(image::ImageFormat::Png | image::ImageFormat::Jpeg | image::ImageFormat::WebP)
    ) {
        return Err(Status::InvalidImage);
    }
    let mut limits = Limits::default();
    limits.max_image_width = Some(8192);
    limits.max_image_height = Some(8192);
    limits.max_alloc = Some(64 * 1024 * 1024);
    reader.limits(limits);
    let mut decoder = reader.into_decoder().map_err(|_| Status::InvalidImage)?;
    let (width, height) = decoder.dimensions();
    // Grayscale sources can expand threefold when retained as RGB.
    if width == 0
        || height == 0
        || u64::from(width) * u64::from(height) > (64 * 1024 * 1024) / 3
        || decoder.total_bytes() > 64 * 1024 * 1024
    {
        return Err(Status::InvalidImage);
    }
    let orientation = decoder.orientation().map_err(|_| Status::InvalidImage)?;
    let mut photo = image::DynamicImage::from_decoder(decoder).map_err(|_| Status::InvalidImage)?;
    photo.apply_orientation(orientation);
    if photo.color().has_alpha() {
        // Video is opaque. Composite over black for both the picker and the outgoing
        // image so transparent pixels never expose their hidden RGB channels.
        let mut rgba = photo.into_rgba8();
        for pixel in rgba.pixels_mut() {
            let alpha = u16::from(pixel[3]);
            for channel in &mut pixel.0[..3] {
                *channel = u8::try_from((u16::from(*channel) * alpha + 127) / 255).unwrap_or(0);
            }
            pixel[3] = 255;
        }
        photo = image::DynamicImage::ImageRgba8(rgba);
    }
    Ok(photo)
}

#[cfg(test)]
mod tests;
