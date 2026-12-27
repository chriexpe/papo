//! A demuxed stream's caps read as the SDK's facts: its kind and codec, the parser that gives
//! complete caps and frame flags for it, and its video or audio facts with what the scan
//! measured (rate, bitrate, frame spacing).
//!
//! Owns the caps names. Scanning the streams is the probe's.

use gstreamer as gst;
use gstreamer_video::{VideoColorimetry, VideoTransferFunction};
use papo_sdk::{AudioCoding, AudioFacts, Chroma, FrameRate, VideoCoding, VideoFacts};

/// What a stream carries.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum StreamKind {
    Video(VideoCoding),
    Audio(AudioCoding),
    /// Subtitles, data, or anything else a re-encode drops.
    Other,
}

impl StreamKind {
    /// The kind a demuxer's caps say.
    pub(super) fn of(caps: &gst::CapsRef) -> Self {
        let Some(structure) = caps.structure(0) else {
            return Self::Other;
        };
        let name = structure.name().as_str();
        let mpeg_version = structure.get::<i32>("mpegversion").ok();
        match name {
            "video/x-h264" => Self::Video(VideoCoding::H264),
            "video/x-h265" => Self::Video(VideoCoding::Hevc),
            "video/x-vp8" => Self::Video(VideoCoding::Vp8),
            "video/x-vp9" => Self::Video(VideoCoding::Vp9),
            "video/x-av1" => Self::Video(VideoCoding::Av1),
            "audio/mpeg" if mpeg_version == Some(4) || mpeg_version == Some(2) => {
                Self::Audio(AudioCoding::Aac)
            }
            "audio/mpeg" => Self::Audio(AudioCoding::Mp3),
            "audio/x-opus" => Self::Audio(AudioCoding::Opus),
            "audio/x-vorbis" => Self::Audio(AudioCoding::Vorbis),
            "audio/x-flac" => Self::Audio(AudioCoding::Flac),
            "audio/x-raw" => Self::Audio(AudioCoding::Pcm),
            _ if name.starts_with("video/") || name.starts_with("image/") => {
                Self::Video(VideoCoding::Other)
            }
            _ if name.starts_with("audio/") => Self::Audio(AudioCoding::Other),
            _ => Self::Other,
        }
    }

    /// The parser that completes this stream's caps and frame flags, when one is registered:
    /// a copy needs its stream format settled, and the probe its bit depth and chroma.
    pub(super) fn parser(self) -> Option<&'static str> {
        let name = match self {
            Self::Video(VideoCoding::H264) => "h264parse",
            Self::Video(VideoCoding::Hevc) => "h265parse",
            Self::Video(VideoCoding::Vp9) => "vp9parse",
            Self::Video(VideoCoding::Av1) => "av1parse",
            Self::Audio(AudioCoding::Aac) => "aacparse",
            Self::Audio(AudioCoding::Mp3) => "mpegaudioparse",
            Self::Audio(AudioCoding::Opus) => "opusparse",
            Self::Audio(AudioCoding::Flac) => "flacparse",
            _ => return None,
        };
        gst::ElementFactory::find(name).map(|_| name)
    }
}

/// What a scan measured on one stream, in running time.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(super) struct Measured {
    /// Buffers seen.
    pub(super) frames: u64,
    /// Their bytes.
    pub(super) bytes: u64,
    /// The first buffer's time, in nanoseconds.
    pub(super) first_ns: Option<u64>,
    /// The latest end (time plus duration) seen, in nanoseconds.
    pub(super) end_ns: Option<u64>,
    /// The shortest and longest gap between two buffers' times in presentation order, in
    /// nanoseconds.
    pub(super) shortest_gap_ns: Option<u64>,
    pub(super) longest_gap_ns: Option<u64>,
}

impl Measured {
    /// Its length, in nanoseconds.
    pub(super) fn length_ns(&self) -> u64 {
        match (self.first_ns, self.end_ns) {
            (Some(first), Some(end)) => end.saturating_sub(first),
            _ => 0,
        }
    }

    /// Its bits per second, measured.
    fn bitrate_bps(&self) -> Option<u64> {
        let length_ns = self.length_ns();
        (length_ns > 0).then(|| {
            let bits = u128::from(self.bytes) * 8 * 1_000_000_000;
            u64::try_from(bits / u128::from(length_ns)).unwrap_or(u64::MAX)
        })
    }

    /// Its average frame rate, in frames per thousand seconds.
    fn millihertz(&self) -> Option<u32> {
        let length_ns = self.length_ns();
        (length_ns > 0 && self.frames > 1).then(|| {
            let rate = u128::from(self.frames) * 1_000 * 1_000_000_000 / u128::from(length_ns);
            u32::try_from(rate).unwrap_or(u32::MAX)
        })
    }
}

/// How far the measured average may be from a stated rate, in millihertz, before frames are
/// said to come unevenly (the desktop's tolerance between the average and the base rate).
const VARIABLE_RATE_MILLIHERTZ: u64 = 50;

/// How much longer than the shortest gap the longest may be before frames are said to come
/// unevenly when no rate is stated: a fifth, past rounding.
const GAP_SPREAD_PERCENT: u64 = 120;

/// A video stream's facts from its parsed caps, its orientation tag and what the scan measured.
pub(super) fn video_facts(
    coding: VideoCoding,
    caps: &gst::CapsRef,
    rotation_degrees: u16,
    measured: &Measured,
) -> VideoFacts {
    let structure = caps.structure(0);
    let int = |field: &str| {
        structure
            .and_then(|structure| structure.get::<i32>(field).ok())
            .and_then(|value| u32::try_from(value).ok())
            .unwrap_or(0)
    };
    let (width, height) = (int("width"), int("height"));
    let mut video = VideoFacts::new(coding, width, height);
    let mut shown_width = u64::from(width);
    let shown_height = u64::from(height);
    if let Some(aspect) =
        structure.and_then(|structure| structure.get::<gst::Fraction>("pixel-aspect-ratio").ok())
        && aspect.numer() > 0
        && aspect.denom() > 0
    {
        let (numerator, denominator) =
            (aspect.numer().unsigned_abs(), aspect.denom().unsigned_abs());
        shown_width = (shown_width * u64::from(numerator) + u64::from(denominator) / 2)
            / u64::from(denominator);
    }
    let (mut display_width, mut display_height) = (
        u32::try_from(shown_width).unwrap_or(u32::MAX),
        u32::try_from(shown_height).unwrap_or(u32::MAX),
    );
    if rotation_degrees == 90 || rotation_degrees == 270 {
        std::mem::swap(&mut display_width, &mut display_height);
    }
    video.display_width = display_width;
    video.display_height = display_height;
    video.rotation_degrees = rotation_degrees;

    let stated = structure
        .and_then(|structure| structure.get::<gst::Fraction>("framerate").ok())
        .and_then(|rate| {
            FrameRate::new(
                u32::try_from(rate.numer()).ok()?,
                u32::try_from(rate.denom()).ok()?,
            )
        });
    let average = measured
        .millihertz()
        .and_then(|millihertz| FrameRate::new(millihertz, 1_000));
    // The average, as the desktop reads it, in the stated fraction when the two agree.
    let off_stated = match (stated, average) {
        (Some(stated), Some(average)) => {
            stated.millihertz().abs_diff(average.millihertz()) > VARIABLE_RATE_MILLIHERTZ
        }
        _ => false,
    };
    video.frame_rate = if off_stated {
        average
    } else {
        stated.or(average)
    };
    let uneven = match (measured.shortest_gap_ns, measured.longest_gap_ns) {
        (Some(shortest), Some(longest)) => {
            longest.saturating_mul(100) > shortest.saturating_mul(GAP_SPREAD_PERCENT)
        }
        _ => false,
    };
    video.variable_frame_rate = off_stated || (stated.is_none() && uneven);

    let text = |field: &str| {
        structure
            .and_then(|structure| structure.get::<&str>(field).ok())
            .unwrap_or_default()
    };
    video.bit_depth = u8::try_from(int("bit-depth-luma"))
        .ok()
        .filter(|bits| *bits > 0)
        .unwrap_or(8);
    video.chroma = match text("chroma-format") {
        "4:2:0" | "" => Chroma::Yuv420,
        "4:2:2" => Chroma::Yuv422,
        "4:4:4" => Chroma::Yuv444,
        _ => Chroma::Other,
    };
    video.hdr = text("colorimetry")
        .parse::<VideoColorimetry>()
        .is_ok_and(|colorimetry| {
            matches!(
                colorimetry.transfer(),
                VideoTransferFunction::Smpte2084 | VideoTransferFunction::AribStdB67
            )
        });
    video.bitrate_bps = measured.bitrate_bps();
    video
}

/// An audio stream's facts from its parsed caps and what the scan measured.
pub(super) fn audio_facts(
    coding: AudioCoding,
    caps: &gst::CapsRef,
    measured: &Measured,
) -> AudioFacts {
    let structure = caps.structure(0);
    let int = |field: &str| structure.and_then(|structure| structure.get::<i32>(field).ok());
    let channels = int("channels")
        .and_then(|channels| u16::try_from(channels).ok())
        .unwrap_or(1);
    let rate = int("rate")
        .and_then(|rate| u32::try_from(rate).ok())
        .unwrap_or(0);
    let mut audio = AudioFacts::new(coding, channels, rate);
    audio.bitrate_bps = measured.bitrate_bps();
    audio
}

/// The clockwise turn an `image-orientation` tag asks for: 0, 90, 180 or 270. Flips are not
/// turns and read as none.
pub(super) fn rotation(orientation: &str) -> u16 {
    match orientation {
        "rotate-90" => 90,
        "rotate-180" => 180,
        "rotate-270" => 270,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    //! Caps as the parsers settle them, read as the facts the SDK plans with.

    use super::*;

    fn caps(text: &str) -> gst::Caps {
        gst::init().unwrap();
        text.parse().unwrap()
    }

    #[test]
    fn codecs_are_read_from_their_caps_names() {
        let kind = |text| StreamKind::of(&caps(text));
        assert_eq!(kind("video/x-h264"), StreamKind::Video(VideoCoding::H264));
        assert_eq!(
            kind("audio/mpeg, mpegversion=4"),
            StreamKind::Audio(AudioCoding::Aac)
        );
        assert_eq!(
            kind("audio/mpeg, mpegversion=1, layer=3"),
            StreamKind::Audio(AudioCoding::Mp3)
        );
        assert_eq!(kind("image/jpeg"), StreamKind::Video(VideoCoding::Other));
        assert_eq!(kind("text/x-raw"), StreamKind::Other);
    }

    #[test]
    fn a_turned_hdr_stream_reads_shown_size_depth_and_transfer() {
        let parsed = caps(
            "video/x-h265, width=3840, height=2160, framerate=30/1, pixel-aspect-ratio=1/1, \
             chroma-format=4:2:0, bit-depth-luma=10, colorimetry=bt2100-pq",
        );
        let measured = Measured {
            frames: 300,
            bytes: 12_500_000,
            first_ns: Some(0),
            end_ns: Some(10_000_000_000),
            ..Measured::default()
        };
        let video = video_facts(VideoCoding::Hevc, &parsed, 90, &measured);
        assert_eq!((video.display_width, video.display_height), (2160, 3840));
        assert_eq!(video.bit_depth, 10);
        assert!(video.hdr);
        assert!(!video.variable_frame_rate);
        assert_eq!(video.bitrate_bps, Some(10_000_000));
        assert_eq!(video.frame_rate, FrameRate::new(30, 1));
    }

    #[test]
    fn an_average_off_the_stated_rate_is_variable() {
        let parsed = caps("video/x-h264, width=1280, height=720, framerate=60/1");
        let measured = Measured {
            frames: 400,
            bytes: 1,
            first_ns: Some(0),
            end_ns: Some(10_000_000_000),
            ..Measured::default()
        };
        let video = video_facts(VideoCoding::H264, &parsed, 0, &measured);
        assert!(video.variable_frame_rate);
        assert_eq!(
            video.frame_rate,
            FrameRate::new(40_000, 1_000),
            "the average"
        );
    }
}
