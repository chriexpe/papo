//! This iPhone's screen in calls: Swift captures it and hands each frame here, and papo-call's
//! frame-fed screen (`HostScreen::frames`) carries it into the call as the SDK's
//! `FfiScreenSource`.
//!
//! What may be captured, and when that begins, is Swift's. Once nobody holds the screen any more
//! (the share stopped, the call ended, the source was never used), Swift hears it, from whatever
//! thread let go. The C contract is in `ios/app/Native/papo_sdk_ios.h`.

use crate::picture::Picture;
use papo_call::{
    BgraFrame, ColourMatrix, ColourRange, ColourTransfer, HostScreen, Nv12Planes, ScreenFrames,
    VideoColour, VideoRotation,
};
use papo_ffi::call_native::FfiScreenSource;
use std::{ffi::c_void, slice, sync::Arc};

/// Who captures the screen. `released` is called once, on any thread, and must not wait.
#[repr(C)]
pub struct Host {
    /// Handed to `released`.
    pub context: *mut c_void,
    /// Nobody holds the screen any more.
    pub released: extern "C" fn(*mut c_void),
}

// SAFETY: The C contract lets `released` be called with `context` on any thread.
unsafe impl Send for Host {}

impl Drop for Host {
    fn drop(&mut self) {
        (self.released)(self.context);
    }
}

/// One frame, as iOS has it in memory.
#[repr(C)]
pub struct Frame {
    /// Its size, and with two planes how its numbers mean colours.
    pub picture: Picture,
    /// How many quarter turns to the right make it upright: 0 to 3.
    pub quarter_turns: u32,
    /// BGRA pixels, or only their brightness when `chroma` isn't null.
    pub pixels: *const u8,
    /// From one row of `pixels` to the next.
    pub stride_bytes: usize,
    /// Pairs of colours (Cb, Cr), half as high and wide, or null.
    pub chroma: *const u8,
    /// From one row of `chroma` to the next.
    pub chroma_stride_bytes: usize,
}

/// A screen that `host` captures: the source for a call, and where its frames go.
pub fn shared(host: Host) -> (Arc<FfiScreenSource>, ScreenFrames) {
    let (screen, frames) = HostScreen::frames(move || drop(host));
    (FfiScreenSource::from_native(Arc::new(screen)), frames)
}

/// Copies `frame` into the call. One that can't be read is left out.
///
/// # Safety
/// Each plane of `frame` has whole rows, all but the last one with their stride, and stays as it is
/// until this returns.
pub unsafe fn push(frames: &ScreenFrames, frame: &Frame) -> bool {
    let rotation = match frame.quarter_turns {
        0 => VideoRotation::Upright,
        1 => VideoRotation::Right,
        2 => VideoRotation::Down,
        3 => VideoRotation::Left,
        _ => return false,
    };
    let Picture {
        width_px,
        height_px,
        ..
    } = frame.picture;
    let (width, height) = (width_px as usize, height_px as usize);
    let is_bgra = frame.chroma.is_null();
    let row_bytes = if is_bgra {
        width.saturating_mul(4)
    } else {
        width
    };
    // SAFETY: The caller's contract.
    let Some(pixels) = (unsafe { plane(frame.pixels, frame.stride_bytes, row_bytes, height) })
    else {
        return false;
    };
    if is_bgra {
        let bgra = BgraFrame {
            width: width_px,
            height: height_px,
            bytes_per_row: frame.stride_bytes,
            pixels,
        };
        return frames.push_turned(bgra, rotation);
    }
    let (pair_bytes, pair_rows) = (width.div_ceil(2) * 2, height.div_ceil(2));
    // SAFETY: The caller's contract.
    let chroma = unsafe {
        plane(
            frame.chroma,
            frame.chroma_stride_bytes,
            pair_bytes,
            pair_rows,
        )
    };
    let (Some(chroma), Ok(luma_stride), Ok(chroma_stride)) = (
        chroma,
        i32::try_from(frame.stride_bytes),
        i32::try_from(frame.chroma_stride_bytes),
    ) else {
        return false;
    };
    let nv12 = Nv12Planes {
        size_px: [width_px, height_px],
        planes: [pixels, chroma],
        strides: [luma_stride, chroma_stride],
        colour: colour(frame.picture),
    };
    frames.push_nv12(&nv12, rotation)
}

/// `rows` rows of `row_bytes` bytes, `stride_bytes` apart. `None` when that is no plane.
///
/// # Safety
/// `start` is null, or points to that many bytes, which nobody changes for as long as `'a`.
unsafe fn plane<'a>(
    start: *const u8,
    stride_bytes: usize,
    row_bytes: usize,
    rows: usize,
) -> Option<&'a [u8]> {
    if start.is_null() || row_bytes == 0 || stride_bytes < row_bytes {
        return None;
    }
    let length = rows
        .checked_sub(1)?
        .checked_mul(stride_bytes)?
        .checked_add(row_bytes)?;
    // SAFETY: The caller's contract.
    Some(unsafe { slice::from_raw_parts(start, length) })
}

fn colour(picture: Picture) -> VideoColour {
    VideoColour {
        matrix: match picture.matrix {
            709 => ColourMatrix::Bt709,
            2020 => ColourMatrix::Bt2020,
            _ => ColourMatrix::Bt601,
        },
        range: if picture.full_range {
            ColourRange::Full
        } else {
            ColourRange::Limited
        },
        transfer: ColourTransfer::Other,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        ptr,
        sync::atomic::{AtomicUsize, Ordering},
    };

    extern "C" fn count(context: *mut c_void) {
        // SAFETY: Every context here points to a counter that is leaked.
        unsafe { &*context.cast::<AtomicUsize>() }.fetch_add(1, Ordering::Relaxed);
    }

    fn host() -> (Host, &'static AtomicUsize) {
        gstreamer::init().unwrap();
        let released: &'static AtomicUsize = Box::leak(Box::default());
        let host = Host {
            context: ptr::from_ref(released).cast_mut().cast(),
            released: count,
        };
        (host, released)
    }

    #[test]
    fn the_host_hears_once_that_nobody_holds_the_screen_and_its_frames_go_nowhere_then() {
        let (host, released) = host();
        let (source, frames) = shared(host);
        assert_eq!(released.load(Ordering::Relaxed), 0);
        source.release();
        drop(source);
        assert_eq!(released.load(Ordering::Relaxed), 1);
        let pixels = [0; 4];
        let frame = Frame {
            picture: Picture {
                width_px: 1,
                height_px: 1,
                matrix: 709,
                full_range: true,
            },
            quarter_turns: 0,
            pixels: pixels.as_ptr(),
            stride_bytes: 4,
            chroma: ptr::null(),
            chroma_stride_bytes: 0,
        };
        // SAFETY: One pixel is there.
        assert!(!unsafe { push(&frames, &frame) });
    }

    #[test]
    fn no_memory_is_read_for_a_frame_that_cannot_be_one() {
        let bytes = [0; 8];
        // SAFETY: Each of them is refused before anything is read, or has its bytes.
        unsafe {
            assert!(plane(ptr::null(), 4, 4, 1).is_none(), "nowhere");
            assert!(plane(bytes.as_ptr(), 4, 8, 1).is_none(), "narrow rows");
            assert!(plane(bytes.as_ptr(), 4, 4, 0).is_none(), "no rows");
            assert!(plane(bytes.as_ptr(), 4, 0, 1).is_none(), "empty rows");
            assert!(
                plane(bytes.as_ptr(), usize::MAX, 4, 3).is_none(),
                "too large"
            );
            assert_eq!(plane(bytes.as_ptr(), 5, 3, 2).map(<[u8]>::len), Some(8));
        }
    }
}
