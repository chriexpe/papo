//! A screen whose frames the host pushes, one by one, as a capture API hands them over (macOS's
//! ScreenCaptureKit, Android's `MediaProjection`), where no GStreamer element reads the screen
//! itself.
//!
//! The host holds [`ScreenFrames`] and pushes each frame, of any size, as BGRA, RGBA or NV12
//! (whichever its capture API hands out, so it never converts one itself; how each is read is
//! `screen_pixels`'s); the engine asks
//! the screen for a source element each time it opens a capture, and the newest one takes the
//! frames from then on. A still screen sends nothing new, so the last frame goes again every
//! [`KEEPALIVE`]: a capture opened on a still screen gets its first picture, and a receiver that
//! joins or asks for a keyframe still gets one (what `keepalive-time` does for PipeWire). Converting, scaling and limiting the rate are the
//! capture's (`screen_capture`); choosing the screen and stopping it are the host's.

use std::sync::{Arc, Mutex, PoisonError, Weak};
use std::time::{Duration, Instant};

use crate::{
    BgraFrame, Nv12Planes, RgbaFrame, VideoRotation,
    screen_pixels::{four_byte_sample, nv12_sample},
};
use gst::prelude::*;
use gstreamer as gst;
use gstreamer_app as app;
use gstreamer_video::VideoFormat;

/// How long a still screen goes without a frame before its last one is pushed again.
const KEEPALIVE: Duration = Duration::from_secs(1);
/// How often the keepalive looks: often enough that a still screen repeats close to
/// [`KEEPALIVE`].
const KEEPALIVE_LOOK: Duration = Duration::from_millis(250);

/// The host's side of a frame-fed screen: where its frames go. Cloning shares the screen.
#[derive(Clone)]
pub struct ScreenFrames {
    shared: Arc<Mutex<Feed>>,
}

/// What a frame-fed screen holds between its host and its source elements.
#[derive(Default)]
struct Feed {
    /// The source element the newest capture reads; `None` before the first.
    source: Option<app::AppSrc>,
    /// The last frame pushed, with its size, and when: what the keepalive pushes again.
    last: Option<(gst::Sample, Instant)>,
    /// The screen was let go of: frames are refused and the keepalive ends, though the host
    /// may still hold its side a while.
    closed: bool,
}

impl ScreenFrames {
    /// A new frame-fed screen's feed. Its keepalive runs until every clone is dropped.
    pub(crate) fn new() -> Self {
        let frames = Self {
            shared: Arc::new(Mutex::new(Feed::default())),
        };
        let weak = Arc::downgrade(&frames.shared);
        let spawned = std::thread::Builder::new()
            .name("papo-screen-keepalive".into())
            .spawn(move || keep_alive(&weak));
        if let Err(error) = spawned {
            // A screen that changes still sends; only a still one goes quiet.
            log::warn!("no keepalive for a shared screen: {error}");
        }
        frames
    }

    /// Pushes `frame` to the capture open now. Returns whether it was taken: not before a
    /// capture opens, and not when the frame's sizes don't hold its pixels.
    pub fn push(&self, frame: BgraFrame<'_>) -> bool {
        self.push_turned(frame, VideoRotation::Upright)
    }

    /// [`push`](Self::push) for a frame that `rotation` turns upright.
    pub fn push_turned(&self, frame: BgraFrame<'_>, rotation: VideoRotation) -> bool {
        self.push_sample(four_byte_sample(frame, VideoFormat::Bgra, rotation))
    }

    /// [`push`](Self::push) for a frame whose pixels are in RGBA order.
    pub fn push_rgba(&self, frame: RgbaFrame<'_>) -> bool {
        let RgbaFrame {
            width,
            height,
            bytes_per_row,
            pixels,
        } = frame;
        // The same rows; only the caps say the bytes' order.
        let rows = BgraFrame {
            width,
            height,
            bytes_per_row,
            pixels,
        };
        self.push_sample(four_byte_sample(
            rows,
            VideoFormat::Rgba,
            VideoRotation::Upright,
        ))
    }

    /// [`push`](Self::push) for a frame of two planes that `rotation` turns upright.
    pub fn push_nv12(&self, frame: &Nv12Planes<'_>, rotation: VideoRotation) -> bool {
        self.push_sample(nv12_sample(frame, rotation))
    }

    /// `None` for a frame that can't be read.
    fn push_sample(&self, sample: Option<gst::Sample>) -> bool {
        let Some(sample) = sample else {
            return false;
        };
        let mut feed = self.shared.lock().unwrap_or_else(PoisonError::into_inner);
        if feed.closed {
            return false;
        }
        feed.last = Some((sample.clone(), Instant::now()));
        feed.source
            .as_ref()
            .is_some_and(|source| source.push_sample(&sample).is_ok())
    }

    /// A new source element for a capture: it takes the frames from now on (a still screen's
    /// last one through the keepalive, as a source takes nothing before its capture starts).
    pub(crate) fn source(&self) -> gst::Element {
        let source = app::AppSrc::builder()
            .format(gst::Format::Time)
            .is_live(true)
            .do_timestamp(true)
            .max_buffers(2)
            // Counted in frames only: one large screen's frame is past the default byte limit.
            .max_bytes(0)
            .block(false)
            .leaky_type(app::AppLeakyType::Downstream)
            .build();
        let mut feed = self.shared.lock().unwrap_or_else(PoisonError::into_inner);
        feed.source = Some(source.clone());
        source.upcast()
    }

    /// Ends the feed: the screen was let go of. Its source and last frame go now.
    pub(crate) fn close(&self) {
        let mut feed = self.shared.lock().unwrap_or_else(PoisonError::into_inner);
        feed.closed = true;
        feed.source = None;
        feed.last = None;
    }

    /// Pushes the last frame again if none came for [`KEEPALIVE`]. Returns whether it was due.
    fn repeat_if_still(&self, now: Instant) -> bool {
        let mut feed = self.shared.lock().unwrap_or_else(PoisonError::into_inner);
        let Some((sample, at)) = &mut feed.last else {
            return false;
        };
        if now.duration_since(*at) < KEEPALIVE {
            return false;
        }
        *at = now;
        let sample = sample.clone();
        if let Some(source) = &feed.source {
            let _ = source.push_sample(&sample);
        }
        true
    }
}

/// The keepalive: looks every [`KEEPALIVE_LOOK`] until the screen is let go of or gone.
fn keep_alive(shared: &Weak<Mutex<Feed>>) {
    loop {
        std::thread::sleep(KEEPALIVE_LOOK);
        let Some(shared) = shared.upgrade() else {
            return;
        };
        let frames = ScreenFrames { shared };
        if frames
            .shared
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .closed
        {
            return;
        }
        let _due = frames.repeat_if_still(Instant::now());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn frame(width: u32, height: u32, bytes_per_row: usize, pixels: &[u8]) -> BgraFrame<'_> {
        BgraFrame {
            width,
            height,
            bytes_per_row,
            pixels,
        }
    }

    #[test]
    fn the_newest_source_takes_the_frames() {
        crate::init_gstreamer().unwrap();
        let frames = ScreenFrames::new();
        let pixels = vec![9u8; 4 * 4 * 2];
        assert!(!frames.push(frame(4, 2, 16, &pixels)), "no capture yet");
        let _first = frames.source();
        let second = frames.source();
        let taking = frames.shared.lock().unwrap().source.clone().unwrap();
        assert_eq!(taking.upcast::<gst::Element>(), second);
    }

    #[test]
    fn each_frame_goes_in_the_byte_order_its_host_handed_out() {
        crate::init_gstreamer().unwrap();
        let frames = ScreenFrames::new();
        let pixels = vec![9u8; 4 * 2 * 2];
        let format = |frames: &ScreenFrames| {
            let feed = frames.shared.lock().unwrap();
            let caps = feed.last.as_ref().unwrap().0.caps().unwrap().to_owned();
            caps.structure(0).unwrap().get::<String>("format").unwrap()
        };
        frames.push(frame(2, 2, 8, &pixels));
        assert_eq!(format(&frames), "BGRA");
        frames.push_rgba(RgbaFrame {
            width: 2,
            height: 2,
            bytes_per_row: 8,
            pixels: &pixels,
        });
        assert_eq!(format(&frames), "RGBA");
    }

    #[test]
    fn a_still_screen_repeats_its_last_frame_after_the_keepalive() {
        crate::init_gstreamer().unwrap();
        let frames = ScreenFrames::new();
        let start = Instant::now();
        assert!(!frames.repeat_if_still(start), "nothing to repeat yet");
        let pixels = vec![9u8; 4 * 2 * 2];
        frames.push(frame(2, 2, 8, &pixels));
        let pushed_at = frames.shared.lock().unwrap().last.as_ref().unwrap().1;
        assert!(!frames.repeat_if_still(pushed_at + KEEPALIVE / 2));
        assert!(frames.repeat_if_still(pushed_at + KEEPALIVE));
        assert!(
            !frames.repeat_if_still(pushed_at + KEEPALIVE + KEEPALIVE / 2),
            "the repeat counts as a frame"
        );
    }

    #[test]
    fn a_closed_feed_takes_no_more_frames_and_keeps_none() {
        crate::init_gstreamer().unwrap();
        let frames = ScreenFrames::new();
        let _source = frames.source();
        let pixels = vec![9u8; 4 * 2 * 2];
        frames.push(frame(2, 2, 8, &pixels));
        frames.close();
        assert!(!frames.push(frame(2, 2, 8, &pixels)));
        let feed = frames.shared.lock().unwrap();
        assert!(feed.source.is_none() && feed.last.is_none());
    }
}
