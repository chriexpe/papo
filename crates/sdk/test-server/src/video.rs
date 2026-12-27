//! A video that a player can play, for messages that carry one. Serving it is `encoded_media`'s.
//!
//! It was drawn with ffmpeg and shows a test picture that counts the seconds, with a quiet tone. Its
//! index is at the end of the file, as in what a phone records, so a player has to ask for that part
//! before it can show anything. Its pictures take far more than they need, also as in what a phone
//! records, so making it smaller leaves less than half:
//!
//! ```text
//! ffmpeg -f lavfi -i testsrc=size=320x180:rate=5:duration=15 \
//!     -f lavfi -i sine=frequency=330:duration=15:sample_rate=16000 -af volume=0.05 \
//!     -c:v libx264 -profile:v baseline -preset ultrafast -crf 10 -g 25 \
//!     -keyint_min 25 -sc_threshold 0 -pix_fmt yuv420p \
//!     -c:a aac -b:a 8k -ac 1 -map_metadata -1 \
//!     -fflags +bitexact -flags:v +bitexact -flags:a +bitexact video.mp4
//! ```

/// Fifteen seconds of H.264 and AAC in an MP4.
pub const VIDEO_MP4: &[u8] = include_bytes!("testdata/video.mp4");

/// As long as [`VIDEO_MP4`] and far fewer bytes, for what an exporter makes of it:
///
/// ```sh
/// ffmpeg -f lavfi -i testsrc2=s=64x36:r=5:d=15 \
///     -c:v libx264 -preset veryslow -crf 40 -pix_fmt yuv420p -map_metadata -1 \
///     -movflags +faststart -fflags +bitexact -flags:v +bitexact video-small.mp4
/// ```
pub const SMALL_VIDEO_MP4: &[u8] = include_bytes!("testdata/video-small.mp4");
/// Its width in pixels.
pub const VIDEO_WIDTH_PX: u32 = 320;
/// Its height in pixels.
pub const VIDEO_HEIGHT_PX: u32 = 180;
