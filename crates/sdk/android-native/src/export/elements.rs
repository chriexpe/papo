//! The elements the exporter's pipelines are built from: which decoder and AAC encoder to use,
//! the queues between a demuxer and its branches, the room an MP4 muxer reserves for its index,
//! and how a branch that can't be built fails the run.
//!
//! Owns element choices and their settings. Building each job's pipeline is the job's.

use gstreamer as gst;
use gstreamer::prelude::*;
use papo_sdk::{AudioCoding, ExportFailure, MediaFacts};

/// The AAC encoder for mono and stereo: `VisualOn`'s (Christian's choice, measured on the phone).
const STEREO_AAC: &str = "voaacenc";

/// The AAC encoder for more channels, which `VisualOn`'s can't carry: `FFmpeg`'s.
const SURROUND_AAC: &str = "avenc_aac";

/// How much longer than the kept part the index room is made, in nanoseconds.
const INDEX_ROOM_MARGIN_NS: u64 = 10_000_000_000;

/// Index bytes a sample takes in an MP4, at most: its size, time, composition offset, sync flag
/// and a share of its chunk entries.
const INDEX_BYTES_PER_SAMPLE: u64 = 32;

/// Index bytes a track takes besides its samples, per second of room: the muxer's own default.
const INDEX_BYTES_PER_SECOND_FLOOR: u64 = 550;

/// Samples a second assumed for a stream whose rate isn't known: 120 frames.
const UNKNOWN_SAMPLES_PER_SECOND: u64 = 120;

/// The AAC encoder for a stream of `channels`, among those linked here: `VisualOn`'s for one or
/// two, `FFmpeg`'s past that, so 5.1 sound keeps its channels; either when the other is missing.
pub(super) fn aac_encoder(channels: u16) -> Option<&'static str> {
    let preferred = if channels > 2 {
        [SURROUND_AAC, STEREO_AAC]
    } else {
        [STEREO_AAC, SURROUND_AAC]
    };
    preferred
        .into_iter()
        .find(|name| gst::ElementFactory::find(name).is_some())
}

/// The decoder for `caps`: a real audio or video decoder (not a bin or a decrypter that only
/// claims any caps), `FFmpeg`'s when it takes them (platform decoders can't hand their frames
/// over in system memory on every phone), else the highest-ranked one. None for raw audio,
/// which needs none.
pub(super) fn decoder_for(caps: &gst::CapsRef) -> Option<gst::ElementFactory> {
    let decoders =
        gst::ElementFactory::factories_with_type(gst::ElementFactoryType::DECODER, gst::Rank::NONE);
    let mut fitting: Vec<gst::ElementFactory> = decoders
        .into_iter()
        .filter(|factory| decodes(factory) && factory.can_sink_any_caps(caps))
        .collect();
    fitting.sort_by_key(|factory| {
        (
            !factory.name().starts_with("avdec_"),
            std::cmp::Reverse(factory.rank()),
        )
    });
    fitting.into_iter().next()
}

/// Whether `factory` decodes audio or video, with sink caps of its own.
fn decodes(factory: &gst::ElementFactory) -> bool {
    let klass = factory.klass();
    let media = klass.contains("Audio") || klass.contains("Video");
    let named_caps = factory
        .static_pad_templates()
        .iter()
        .filter(|template| template.direction() == gst::PadDirection::Sink)
        .all(|template| !template.caps().is_any());
    klass.contains("Decoder") && media && !klass.contains("Bin") && named_caps
}

/// Whether `caps` are decoded audio already.
pub(super) fn raw_audio(caps: &gst::CapsRef) -> bool {
    caps.structure(0)
        .is_some_and(|structure| structure.name() == "audio/x-raw")
}

/// Makes the element `name`.
pub(super) fn make(name: &str) -> Result<gst::Element, gst::glib::BoolError> {
    gst::ElementFactory::make(name).build()
}

/// Makes the element `name` while setting a job up: its absence makes the tools unavailable.
pub(super) fn element(name: &str) -> Result<gst::Element, ExportFailure> {
    make(name).map_err(|_| ExportFailure::Unavailable)
}

/// A queue right after a demuxer: one stream never holds the others back (the muxer waits for
/// every stream), at most 64 MiB of compressed data.
pub(super) fn demuxed_queue() -> Result<gst::Element, gst::glib::BoolError> {
    gst::ElementFactory::make("queue")
        .property("max-size-buffers", 0_u32)
        .property("max-size-time", 0_u64)
        .property("max-size-bytes", 64_u32 * 1024 * 1024)
        .build()
}

/// A queue into the muxer that never blocks a branch: x264's delay holds video back while
/// audio arrives, and the muxer waits for both.
pub(super) fn muxer_queue() -> Result<gst::Element, gst::glib::BoolError> {
    gst::ElementFactory::make("queue")
        .property("max-size-buffers", 0_u32)
        .property("max-size-time", 0_u64)
        .property("max-size-bytes", 0_u32)
        .build()
}

/// A sink that takes a stream nobody keeps.
pub(super) fn drain() -> Result<gst::Element, gst::glib::BoolError> {
    gst::ElementFactory::make("fakesink")
        .property("sync", false)
        .property("async", false)
        .build()
}

pub(super) fn missing_pad() -> gst::glib::BoolError {
    gst::glib::bool_error!("a pad was missing")
}

/// Asks an MP4 muxer to write its index first, in room reserved for `length_ns` of the
/// streams `facts` describes: the room grows with the samples a second of the busiest track
/// (a 240 fps slow-motion clip needs ten times the muxer's default).
pub(super) fn reserve_index(muxer: &gst::Element, facts: &MediaFacts, length_ns: u64) {
    let room = length_ns.saturating_add(length_ns / 10) + INDEX_ROOM_MARGIN_NS;
    muxer.set_property("reserved-max-duration", room);
    let per_second = u32::try_from(index_bytes_per_second(facts)).unwrap_or(u32::MAX);
    muxer.set_property("reserved-bytes-per-sec", per_second);
}

/// Index bytes a second of the busiest track takes.
pub(super) fn index_bytes_per_second(facts: &MediaFacts) -> u64 {
    let video = facts.video.map(|video| {
        video
            .frame_rate
            .map_or(UNKNOWN_SAMPLES_PER_SECOND, |rate| {
                rate.millihertz().div_ceil(1_000)
            })
            // A variable-rate recording comes faster than its average at times.
            .saturating_mul(if video.variable_frame_rate { 2 } else { 1 })
    });
    let audio = facts.audio.iter().map(|audio| {
        let per_packet = match audio.codec {
            AudioCoding::Mp3 => 1_152,
            AudioCoding::Opus => 960,
            _ => 1_024,
        };
        u64::from(audio.sample_rate_hz).div_ceil(per_packet)
    });
    let busiest = video.into_iter().chain(audio).max().unwrap_or(0);
    busiest
        .saturating_mul(INDEX_BYTES_PER_SAMPLE)
        .max(INDEX_BYTES_PER_SECOND_FLOOR)
}

/// Why a stream's branch couldn't be built.
#[derive(Debug)]
pub(super) enum BranchError {
    /// Nothing here decodes or carries it.
    Unsupported(&'static str),
    /// Building failed.
    Failed(gst::glib::BoolError),
}

impl From<gst::glib::BoolError> for BranchError {
    fn from(error: gst::glib::BoolError) -> Self {
        Self::Failed(error)
    }
}

/// Ends `bin`'s run with `error`: a stream that can't be kept fails the job rather than leave
/// its output short or its run waiting for an end that never comes.
pub(super) fn fail(bin: &gst::Pipeline, error: &BranchError) {
    let message = match error {
        BranchError::Unsupported(why) => {
            gst::message::Error::builder(gst::StreamError::CodecNotFound, why).build()
        }
        BranchError::Failed(cause) => {
            gst::message::Error::builder(gst::CoreError::Failed, &cause.to_string()).build()
        }
    };
    log::warn!("an export could not take one stream: {error:?}");
    let _ = bin.post_message(message);
}

#[cfg(test)]
mod tests {
    //! Element choices on this machine's registry, and the index room.

    use super::*;
    use papo_sdk::{AudioFacts, FrameRate, ProbedContainer, VideoCoding, VideoFacts};

    #[test]
    fn only_real_decoders_are_chosen_and_raw_audio_needs_none() {
        gst::init().unwrap();
        let raw: gst::Caps = "audio/x-raw, format=S16LE, rate=48000, channels=2"
            .parse()
            .unwrap();
        assert!(raw_audio(&raw));
        assert!(
            decoder_for(&raw).is_none(),
            "no bin or decrypter for raw audio"
        );
        let unknown: gst::Caps = "application/x-papo-unknown".parse().unwrap();
        assert!(decoder_for(&unknown).is_none());
    }

    #[test]
    fn a_slow_motion_clip_reserves_index_room_for_its_frames() {
        let mut facts = MediaFacts::new(ProbedContainer::Mp4, 60_000_000, 1);
        let mut video = VideoFacts::new(VideoCoding::H264, 1920, 1080);
        video.frame_rate = FrameRate::new(240, 1);
        facts.video = Some(video);
        facts.audio = vec![AudioFacts::new(AudioCoding::Aac, 2, 48_000)];
        assert_eq!(index_bytes_per_second(&facts), 240 * INDEX_BYTES_PER_SAMPLE);
        let mut quiet = MediaFacts::new(ProbedContainer::Mp4, 60_000_000, 1);
        quiet.audio = vec![AudioFacts::new(AudioCoding::Aac, 1, 8_000)];
        assert_eq!(index_bytes_per_second(&quiet), INDEX_BYTES_PER_SECOND_FLOOR);
    }
}
