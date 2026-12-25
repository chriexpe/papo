//! The same sound in the two kinds that Papo's people send, for messages that carry one. Serving them
//! is `encoded_media`'s.
//!
//! Both were made with ffmpeg: twelve seconds of a low tone that swells and fades as speech does, so
//! that a drawing of it has something to show. The Ogg has the rate, the channel and the bit rate of
//! Papo's own recordings:
//!
//! ```text
//! wave='0.35*sin(2*PI*220*t)*abs(sin(PI*t*0.8))*(0.25+0.75*abs(sin(PI*t/12)))'
//! ffmpeg -f lavfi -i "aevalsrc='$wave':sample_rate=48000:duration=12" -c:a aac -b:a 24k \
//!     -map_metadata -1 -fflags +bitexact -flags:a +bitexact sound.m4a
//! ffmpeg -f lavfi -i "aevalsrc='$wave':sample_rate=48000:duration=12" -c:a libopus -b:a 32k \
//!     -application voip -map_metadata -1 -fflags +bitexact -flags:a +bitexact sound.ogg
//! ```

/// AAC in an MP4, as phones record.
pub const SOUND_M4A: &[u8] = include_bytes!("testdata/sound.m4a");
/// Opus in an Ogg, as Papo records.
pub const SOUND_OGG: &[u8] = include_bytes!("testdata/sound.ogg");
