//! Hands the pictures of a call to Swift: each frame once, copied into memory that Swift gives for
//! it, on the engine's own thread. What Swift does with a full picture and where it appears are not
//! known here. The C contract is in `ios/app/Native/papo_sdk_ios.h`.

use papo_call::{ColourMatrix, ColourRange, CpuVideoDestination, CpuVideoFrameLease, Nv12Planes};
use papo_ffi::{call_native::FfiVideoDestination, calls::FfiCall};
use papo_sdk::{Uuid, VideoDestinationId, VideoKind, VideoTarget};
use std::{
    ffi::c_void,
    ptr,
    sync::{
        Arc, Mutex, PoisonError, Weak,
        atomic::{AtomicU64, Ordering},
    },
};
use tokio::sync::watch;

static NEXT_DESTINATION: AtomicU64 = AtomicU64::new(1);

/// What a picture is: its size, and how its numbers mean colours.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(C)]
pub struct Picture {
    /// Width in pixels, not 0.
    pub width_px: u32,
    /// Height in pixels, not 0.
    pub height_px: u32,
    /// 601, 709 or 2020: the ITU-R recommendation whose matrix it has.
    pub matrix: u32,
    /// Whether black is 0 and white 255, and not 16 and 235.
    pub full_range: bool,
}

/// Memory for one picture: a plane of brightness, and one of colour pairs (Cb, Cr), half as
/// high and wide.
#[derive(Clone, Copy)]
#[repr(C)]
pub struct Planes {
    /// The first row of brightness.
    pub luma: *mut u8,
    /// From one row of brightness to the next.
    pub luma_stride_bytes: usize,
    /// The first row of colour.
    pub chroma: *mut u8,
    /// From one row of colour to the next.
    pub chroma_stride_bytes: usize,
}

/// Where the pictures go. The functions are called on any thread, but one at a time.
#[repr(C)]
pub struct Screen {
    /// Handed to every function.
    pub context: *mut c_void,
    /// Fills in where to put a picture of this kind, with whole rows for it. False to go without it.
    pub prepare: extern "C" fn(*mut c_void, Picture, *mut Planes) -> bool,
    /// The picture is there.
    pub show: extern "C" fn(*mut c_void),
    /// The last call.
    pub release: extern "C" fn(*mut c_void),
}

// SAFETY: The C contract lets every function be called with `context` on any thread.
unsafe impl Send for Screen {}

impl Drop for Screen {
    fn drop(&mut self) {
        (self.release)(self.context);
    }
}

/// A destination for `call`'s picture of `target`. When it is released, `screen` is released before
/// that returns.
pub fn for_call(call: &FfiCall, target: VideoTarget, screen: Screen) -> Arc<FfiVideoDestination> {
    let (native, released) = destination(target, screen);
    FfiVideoDestination::for_call(native, call.native_handle(), released)
}

/// A destination for the camera while it is tested outside of a call, released as `for_call`'s is.
pub fn for_preview(screen: Screen) -> Arc<FfiVideoDestination> {
    let target = VideoTarget {
        participant: Uuid::nil(),
        kind: VideoKind::Camera,
    };
    let (native, released) = destination(target, screen);
    FfiVideoDestination::for_preview(native, released)
}

fn destination(
    target: VideoTarget,
    screen: Screen,
) -> (Arc<CpuVideoDestination>, watch::Receiver<bool>) {
    let id = VideoDestinationId::from_raw(NEXT_DESTINATION.fetch_add(1, Ordering::Relaxed));
    let native = Arc::new(CpuVideoDestination::new(id, target));
    let (released, observer) = watch::channel(false);
    let screen = Mutex::new(Some(screen));
    let frames = Arc::downgrade(&native);
    native.set_waker(Some(Arc::new(move || {
        if draw_next(&frames, &screen) == Drawing::Over {
            released.send_replace(true);
        }
    })));
    (native, observer)
}

#[derive(PartialEq, Eq)]
enum Drawing {
    GoesOn,
    Over,
}

/// Runs when a frame may be waiting, and once after the destination was revoked.
fn draw_next(frames: &Weak<CpuVideoDestination>, screen: &Mutex<Option<Screen>>) -> Drawing {
    let frames = frames.upgrade();
    // Letting go of a frame runs this again when a newer one waits, so the lock must be free by then.
    let frame;
    let mut screen = screen.lock().unwrap_or_else(PoisonError::into_inner);
    let Some(frames) = frames.filter(|frames| !frames.is_revoked()) else {
        *screen = None;
        return Drawing::Over;
    };
    frame = frames.take();
    if let (Some(frame), Some(screen)) = (&frame, &*screen)
        && frame.is_current()
    {
        draw(frame, screen);
    }
    Drawing::GoesOn
}

fn draw(frame: &CpuVideoFrameLease, screen: &Screen) {
    // A frame that cannot be read is left out; the next one may be whole.
    let _ = frame.with_planes(|from| {
        let picture = Picture {
            width_px: from.size_px[0],
            height_px: from.size_px[1],
            matrix: match from.colour.matrix {
                ColourMatrix::Bt709 => 709,
                ColourMatrix::Bt2020 => 2020,
                _ => 601,
            },
            full_range: from.colour.range == ColourRange::Full,
        };
        let mut to = Planes {
            luma: ptr::null_mut(),
            luma_stride_bytes: 0,
            chroma: ptr::null_mut(),
            chroma_stride_bytes: 0,
        };
        if (screen.prepare)(screen.context, picture, &raw mut to) && copied(from, to) {
            (screen.show)(screen.context);
        }
    });
}

/// Copies both planes. False when either side has no room for whole rows.
fn copied(from: &Nv12Planes<'_>, to: Planes) -> bool {
    let [width, height] = from.size_px.map(|px| px as usize);
    let (chroma_width, chroma_height) = (width.div_ceil(2) * 2, height.div_ceil(2));
    let [luma_stride, chroma_stride] = from.strides.map(|stride| usize::try_from(stride).ok());
    copied_rows(
        from.planes[0],
        luma_stride,
        (to.luma, to.luma_stride_bytes),
        (width, height),
    ) && copied_rows(
        from.planes[1],
        chroma_stride,
        (to.chroma, to.chroma_stride_bytes),
        (chroma_width, chroma_height),
    )
}

fn copied_rows(
    from: &[u8],
    from_stride_bytes: Option<usize>,
    (to, to_stride_bytes): (*mut u8, usize),
    (row_bytes, rows): (usize, usize),
) -> bool {
    let Some(from_stride_bytes) = from_stride_bytes else {
        return false;
    };
    if to.is_null() || row_bytes == 0 || row_bytes > to_stride_bytes {
        return false;
    }
    let whole = from.chunks(from_stride_bytes.max(1)).take(rows);
    if whole.clone().filter(|row| row.len() >= row_bytes).count() < rows {
        return false;
    }
    for (index, row) in whole.enumerate() {
        // SAFETY: `prepare` gave room for `rows` rows of `to_stride_bytes` each, `row` has at least
        // `row_bytes`, and nobody else writes there until `show`.
        unsafe {
            ptr::copy_nonoverlapping(row.as_ptr(), to.add(index * to_stride_bytes), row_bytes);
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    use gstreamer as gst;
    use papo_sdk::VideoDestination;
    use std::sync::atomic::{AtomicBool, AtomicUsize};

    const WIDTH: usize = 4;
    const HEIGHT: usize = 2;
    const STRIDE: usize = 6;

    #[derive(Default)]
    struct Wall {
        luma: Mutex<Vec<u8>>,
        chroma: Mutex<Vec<u8>>,
        picture: Mutex<Option<Picture>>,
        refuses: AtomicBool,
        shown: AtomicUsize,
        released: AtomicUsize,
    }

    fn wall(context: *mut c_void) -> &'static Wall {
        // SAFETY: `hang` leaks the wall that every context points to.
        unsafe { &*context.cast::<Wall>() }
    }

    extern "C" fn prepare(context: *mut c_void, picture: Picture, planes: *mut Planes) -> bool {
        let wall = wall(context);
        *wall.picture.lock().unwrap() = Some(picture);
        let (mut luma, mut chroma) = (wall.luma.lock().unwrap(), wall.chroma.lock().unwrap());
        *luma = vec![0; STRIDE * HEIGHT];
        *chroma = vec![0; STRIDE * HEIGHT / 2];
        // SAFETY: The caller lends memory for one value.
        unsafe {
            *planes = Planes {
                luma: luma.as_mut_ptr(),
                luma_stride_bytes: STRIDE,
                chroma: chroma.as_mut_ptr(),
                chroma_stride_bytes: STRIDE,
            };
        }
        !wall.refuses.load(Ordering::Relaxed)
    }

    extern "C" fn show(context: *mut c_void) {
        wall(context).shown.fetch_add(1, Ordering::Relaxed);
    }

    extern "C" fn release(context: *mut c_void) {
        wall(context).released.fetch_add(1, Ordering::Relaxed);
    }

    fn hang() -> (
        &'static Wall,
        Arc<CpuVideoDestination>,
        watch::Receiver<bool>,
    ) {
        gst::init().unwrap();
        let wall: &'static Wall = Box::leak(Box::default());
        let target = VideoTarget {
            participant: Uuid::from_u128(1),
            kind: VideoKind::Camera,
        };
        let screen = Screen {
            context: ptr::from_ref(wall).cast_mut().cast(),
            prepare,
            show,
            release,
        };
        let (native, released) = destination(target, screen);
        (wall, native, released)
    }

    /// Two rows of brightness from 1 to 8, then one of the colours 100, 101 and 102, 103.
    fn frame() -> gst::Sample {
        let bytes = vec![1, 2, 3, 4, 5, 6, 7, 8, 100, 101, 102, 103];
        let caps = gst::Caps::builder("video/x-raw")
            .field("format", "NV12")
            .field("width", 4)
            .field("height", 2)
            .field("framerate", gst::Fraction::new(15, 1))
            .field("colorimetry", "bt709")
            .build();
        gst::Sample::builder()
            .buffer(&gst::Buffer::from_slice(bytes))
            .caps(&caps)
            .build()
    }

    #[test]
    fn a_frame_is_copied_row_by_row_into_the_memory_that_is_given_for_it() {
        let (wall, native, _released) = hang();
        assert!(native.offer(native.start_route(), &frame()));
        assert_eq!(wall.shown.load(Ordering::Relaxed), 1);
        assert_eq!(
            *wall.luma.lock().unwrap(),
            [1, 2, 3, 4, 0, 0, 5, 6, 7, 8, 0, 0]
        );
        assert_eq!(*wall.chroma.lock().unwrap(), [100, 101, 102, 103, 0, 0]);
        let picture = wall.picture.lock().unwrap().unwrap();
        assert_eq!(
            (picture.width_px as usize, picture.height_px as usize),
            (WIDTH, HEIGHT)
        );
        assert_eq!((picture.matrix, picture.full_range), (709, false));
    }

    #[test]
    fn a_picture_that_is_refused_is_not_shown_and_the_next_one_is() {
        let (wall, native, _released) = hang();
        let route = native.start_route();
        wall.refuses.store(true, Ordering::Relaxed);
        native.offer(route, &frame());
        assert_eq!(wall.shown.load(Ordering::Relaxed), 0);
        wall.refuses.store(false, Ordering::Relaxed);
        native.offer(route, &frame());
        assert_eq!(wall.shown.load(Ordering::Relaxed), 1);
    }

    #[test]
    fn nothing_is_called_after_the_destination_was_let_go() {
        let (wall, native, released) = hang();
        let route = native.start_route();
        native.revoke();
        assert_eq!(wall.released.load(Ordering::Relaxed), 1);
        assert!(*released.borrow());
        native.offer(route, &frame());
        drop(native);
        assert_eq!(wall.shown.load(Ordering::Relaxed), 0);
        assert_eq!(wall.released.load(Ordering::Relaxed), 1);
    }
}
