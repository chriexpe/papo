//! A share's frames as `ScreenCaptureKit` hands them over, into the shared screen
//! (`papo_call::ScreenFrames`): each BGRA pixel buffer is read while locked and pushed. A sample
//! without a picture (no new content on the screen) is skipped: the screen's keepalive repeats
//! the last one. Starting and stopping the stream are `mac`'s.
#![expect(
    unsafe_code,
    reason = "ScreenCaptureKit, Core Media and Core Video calls through objc2"
)]

use objc2::rc::Retained;
use objc2::runtime::{NSObject, NSObjectProtocol};
use objc2::{AllocAnyThread, DefinedClass, define_class, msg_send};
use objc2_core_media::CMSampleBuffer;
use objc2_core_video::{
    CVPixelBuffer, CVPixelBufferGetBaseAddress, CVPixelBufferGetBytesPerRow,
    CVPixelBufferGetHeight, CVPixelBufferGetPixelFormatType, CVPixelBufferGetWidth,
    CVPixelBufferLockBaseAddress, CVPixelBufferLockFlags, CVPixelBufferUnlockBaseAddress,
    kCVPixelFormatType_32BGRA, kCVReturnSuccess,
};
use objc2_screen_capture_kit::{SCStream, SCStreamOutput, SCStreamOutputType};
use papo_call::{BgraFrame, ScreenFrames};

define_class!(
    /// Where a share's stream hands its frames, on the stream's own queue.
    #[unsafe(super(NSObject))]
    #[name = "PapoScreenFrameOutput"]
    #[ivars = ScreenFrames]
    pub(super) struct FrameOutput;

    unsafe impl NSObjectProtocol for FrameOutput {}

    unsafe impl SCStreamOutput for FrameOutput {
        #[unsafe(method(stream:didOutputSampleBuffer:ofType:))]
        fn sample(&self, _stream: &SCStream, sample: &CMSampleBuffer, kind: SCStreamOutputType) {
            if kind != SCStreamOutputType::Screen {
                return;
            }
            // SAFETY: the sample ScreenCaptureKit hands over, valid for this call.
            let Some(pixels) = (unsafe { sample.image_buffer() }) else {
                return;
            };
            let _taken = with_frame(&pixels, |frame| self.ivars().push(frame));
        }
    }
);

impl FrameOutput {
    /// An output pushing to `frames`.
    pub(super) fn new(frames: ScreenFrames) -> Retained<Self> {
        let this = Self::alloc().set_ivars(frames);
        // SAFETY: `NSObject`'s initialiser.
        unsafe { msg_send![super(this), init] }
    }
}

/// Calls `take` with `pixels` as a BGRA frame while its memory is locked for reading; `None` when
/// it isn't BGRA, or its memory can't be read.
fn with_frame<R>(pixels: &CVPixelBuffer, take: impl FnOnce(BgraFrame<'_>) -> R) -> Option<R> {
    if CVPixelBufferGetPixelFormatType(pixels) != kCVPixelFormatType_32BGRA {
        return None;
    }
    // SAFETY: locked for reading, and unlocked below with the same flags.
    let locked = unsafe { CVPixelBufferLockBaseAddress(pixels, CVPixelBufferLockFlags::ReadOnly) };
    if locked != kCVReturnSuccess {
        return None;
    }
    let base = CVPixelBufferGetBaseAddress(pixels);
    let bytes_per_row = CVPixelBufferGetBytesPerRow(pixels);
    let width = u32::try_from(CVPixelBufferGetWidth(pixels)).ok();
    let height = CVPixelBufferGetHeight(pixels);
    let length = bytes_per_row.checked_mul(height);
    let taken = match (base.is_null(), width, u32::try_from(height).ok(), length) {
        (false, Some(width), Some(frame_height), Some(length)) => {
            // SAFETY: a locked single-plane buffer's memory is `bytes_per_row * height` bytes from
            // its base address, readable until it is unlocked below.
            let bytes = unsafe { std::slice::from_raw_parts(base.cast::<u8>(), length) };
            Some(take(BgraFrame {
                width,
                height: frame_height,
                bytes_per_row,
                pixels: bytes,
            }))
        }
        _ => None,
    };
    // SAFETY: locked above with these flags.
    unsafe { CVPixelBufferUnlockBaseAddress(pixels, CVPixelBufferLockFlags::ReadOnly) };
    taken
}

#[cfg(test)]
mod tests {
    use std::ptr::{NonNull, null_mut};

    use objc2_core_foundation::CFRetained;
    use objc2_core_video::CVPixelBufferCreate;

    use super::*;

    /// A BGRA pixel buffer `width` by `height`, each row's pixels set to its row's number and its
    /// padding left as made.
    fn pixel_buffer(width: usize, height: usize) -> CFRetained<CVPixelBuffer> {
        let mut made: *mut CVPixelBuffer = null_mut();
        // SAFETY: an out-pointer to a local, filled on success.
        let created = unsafe {
            CVPixelBufferCreate(
                None,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                None,
                NonNull::from(&mut made),
            )
        };
        assert_eq!(created, kCVReturnSuccess);
        // SAFETY: a buffer just created, owned by this reference.
        let pixels = unsafe { CFRetained::from_raw(NonNull::new(made).unwrap()) };
        // SAFETY: locked for writing, and unlocked below.
        let locked =
            unsafe { CVPixelBufferLockBaseAddress(&pixels, CVPixelBufferLockFlags::empty()) };
        assert_eq!(locked, kCVReturnSuccess);
        let base = CVPixelBufferGetBaseAddress(&pixels).cast::<u8>();
        let bytes_per_row = CVPixelBufferGetBytesPerRow(&pixels);
        for row in 0..height {
            // SAFETY: inside the locked buffer: `row < height`, `width * 4 <= bytes_per_row`.
            let line =
                unsafe { std::slice::from_raw_parts_mut(base.add(row * bytes_per_row), width * 4) };
            line.fill(u8::try_from(row + 1).unwrap());
        }
        // SAFETY: locked above.
        unsafe { CVPixelBufferUnlockBaseAddress(&pixels, CVPixelBufferLockFlags::empty()) };
        pixels
    }

    #[test]
    fn a_pixel_buffer_is_read_with_its_padded_rows() {
        // Three pixels are 12 bytes a row; Core Video pads rows further.
        let pixels = pixel_buffer(3, 2);
        let read = with_frame(&pixels, |frame| {
            assert_eq!((frame.width, frame.height), (3, 2));
            assert!(frame.bytes_per_row >= 12);
            let second = &frame.pixels[frame.bytes_per_row..frame.bytes_per_row + 12];
            (frame.pixels[..12].to_vec(), second.to_vec())
        });
        assert_eq!(read, Some((vec![1; 12], vec![2; 12])));
    }

    #[test]
    fn frames_read_from_a_pixel_buffer_reach_a_capture() {
        papo_call::init_gstreamer().unwrap();
        let (_screen, frames) = papo_call::HostScreen::frames(|| {});
        let pixels = pixel_buffer(4, 2);
        assert_eq!(
            with_frame(&pixels, |frame| frames.push(frame)),
            Some(false),
            "read, though no capture takes it yet"
        );
    }
}
