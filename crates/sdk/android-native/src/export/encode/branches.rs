//! One demuxed stream's branch in an encode: fed to its decoder from the keyframe before the
//! range, cut exactly after decoding (shifted so the output starts at zero), then converted and
//! encoded into the muxer, or into a fake sink in a two-pass encode's analysis pass.
//!
//! Owns the branches and the encoders' settings. The pipeline and its passes are `encode`'s.

use crate::export::cut::{Cut, Window};
use crate::export::elements::{self, BranchError};
use crate::export::gate;
use crate::export::pipeline;
use crate::export::streams::StreamKind;
use gstreamer as gst;
use gstreamer::prelude::*;
use papo_sdk::{EncodeSettings, ExportProgress, VideoRate};

/// x264's encoding threads: a phone keeps the rest for the interface (peak memory grows with
/// each, measured at about 390 MiB at 1080p with four).
const X264_THREADS: u32 = 4;

/// x264's lookahead, in frames: its default (40) doubles the frames held at 1080p.
const X264_LOOKAHEAD_FRAMES: i32 = 20;

/// The highest constant quality x264 takes (its `quantizer` range).
const X264_MOST_QUANTIZER: u32 = 50;

/// The highest bitrate x264 takes, in kilobits a second.
const X264_MOST_KBPS: u32 = 2_048_000;

/// What each stream's branch is built with.
pub(super) struct Branches {
    pub(super) window: Window,
    pub(super) settings: EncodeSettings,
    /// The coded size to encode at.
    pub(super) size: (u32, u32),
    /// x264's statistics base path, in scratch.
    pub(super) stats: String,
    /// Which pass, from 0, of `passes`.
    pub(super) pass: u64,
    pub(super) passes: u64,
    /// The kept part's length, in nanoseconds.
    pub(super) length_ns: u64,
    pub(super) progress: ExportProgress,
}

impl Branches {
    /// Only the first of two passes: video only, its statistics written, nothing else.
    pub(super) fn analysis(&self) -> bool {
        self.passes == 2 && self.pass == 0
    }

    /// demuxer → feed cut → queue → parser → decoder → exact cut and cap → convert and scale →
    /// x264 → `end` (the muxer, or a fake sink in the analysis pass).
    pub(super) fn video(
        &self,
        bin: &gst::Pipeline,
        pad: &gst::Pad,
        end: &gst::Element,
    ) -> Result<(), BranchError> {
        let min_gap_ns = self
            .settings
            .frame_rate
            .map_or(0, |cap| u64::from(cap.min_gap_us) * 1_000);
        let decoded = self.decoded(bin, pad, true)?;
        let convert = elements::make("videoconvert")?;
        let scale = elements::make("videoscale")?;
        let (width, height) = self.size;
        let raw: gst::Caps = format!(
            "video/x-raw, format=I420, width={width}, height={height}, pixel-aspect-ratio=1/1"
        )
        .parse()?;
        let raw_filter = gst::ElementFactory::make("capsfilter")
            .property("caps", &raw)
            .build()?;
        let encoder = self.x264()?;
        let profile = gst::ElementFactory::make("capsfilter")
            .property("caps", "video/x-h264, profile=high".parse::<gst::Caps>()?)
            .build()?;
        let queue = elements::muxer_queue()?;
        let chain = [&convert, &scale, &raw_filter, &encoder, &profile, &queue];
        bin.add_many(chain)?;
        gst::Element::link_many(chain)?;
        link_into(&queue, end, "video_%u")?;
        for element in chain.iter().rev() {
            element.sync_state_with_parent()?;
        }
        let into = convert
            .static_pad("sink")
            .ok_or_else(elements::missing_pad)?;
        self.join(
            &decoded,
            &into,
            Cut::exact(self.window, true, min_gap_ns),
            true,
        )
    }

    /// demuxer → feed cut → queue → parser → decoder (none for raw audio) → exact cut →
    /// convert and resample → AAC → the muxer. The AAC encoder clips the edge buffers to the
    /// range's sample.
    pub(super) fn audio(
        &self,
        bin: &gst::Pipeline,
        pad: &gst::Pad,
        muxer: &gst::Element,
    ) -> Result<(), BranchError> {
        let channels = pad
            .current_caps()
            .and_then(|caps| caps.structure(0)?.get::<i32>("channels").ok())
            .and_then(|channels| u16::try_from(channels).ok())
            .unwrap_or(2);
        let decoded = self.decoded(bin, pad, false)?;
        let convert = elements::make("audioconvert")?;
        let resample = elements::make("audioresample")?;
        let aac = elements::aac_encoder(channels).ok_or(BranchError::Unsupported("no AAC"))?;
        let encoder = elements::make(aac)?;
        encoder.set_property(
            "bitrate",
            i32::try_from(self.settings.audio_bps).unwrap_or(i32::MAX),
        );
        let queue = elements::muxer_queue()?;
        let chain = [&convert, &resample, &encoder, &queue];
        bin.add_many(chain)?;
        gst::Element::link_many(chain)?;
        link_into(&queue, muxer, "audio_%u")?;
        for element in chain.iter().rev() {
            element.sync_state_with_parent()?;
        }
        let into = convert
            .static_pad("sink")
            .ok_or_else(elements::missing_pad)?;
        self.join(&decoded, &into, Cut::exact(self.window, false, 0), false)
    }

    /// A stream nobody keeps, drained until the range is past so its demuxer can stop.
    pub(super) fn discard(
        &self,
        bin: &gst::Pipeline,
        pad: &gst::Pad,
    ) -> Result<(), gst::glib::BoolError> {
        let sink = elements::drain()?;
        bin.add(&sink)?;
        sink.sync_state_with_parent()?;
        gate::attach(pad, Cut::drained(self.window));
        pad.link(&sink.static_pad("sink").ok_or_else(elements::missing_pad)?)
            .map(|_| ())
            .map_err(|_| gst::glib::bool_error!("a dropped stream did not link"))
    }

    /// Cuts the demuxed stream for its decoder and decodes it; returns the pad decoded frames
    /// leave from (the queue's, for raw audio).
    fn decoded(
        &self,
        bin: &gst::Pipeline,
        pad: &gst::Pad,
        video: bool,
    ) -> Result<gst::Pad, BranchError> {
        let caps = pad.current_caps().ok_or_else(elements::missing_pad)?;
        let queue = elements::demuxed_queue()?;
        bin.add(&queue)?;
        let mut chain = vec![queue.clone()];
        if !elements::raw_audio(&caps) {
            if let Some(name) = StreamKind::of(&caps).parser() {
                chain.push(elements::make(name)?);
            }
            let factory =
                elements::decoder_for(&caps).ok_or(BranchError::Unsupported("no decoder"))?;
            chain.push(factory.create().build()?);
        }
        bin.add_many(&chain[1..])?;
        gst::Element::link_many(&chain)?;
        for element in chain.iter().rev() {
            element.sync_state_with_parent()?;
        }
        gate::attach(pad, Cut::feed(self.window, video));
        let queue_in = queue.static_pad("sink").ok_or_else(elements::missing_pad)?;
        pad.link(&queue_in)
            .map_err(|_| gst::glib::bool_error!("a demuxed stream did not link"))?;
        let last = chain.last().ok_or_else(elements::missing_pad)?;
        Ok(last.static_pad("src").ok_or_else(elements::missing_pad)?)
    }

    /// Links decoded frames into a branch through the exact cut, shifted to start at zero,
    /// reporting progress from the video.
    fn join(
        &self,
        decoded: &gst::Pad,
        into: &gst::Pad,
        cut: Cut,
        video: bool,
    ) -> Result<(), BranchError> {
        gate::attach(decoded, cut);
        if video {
            // Before the shift below: the decoder's own running times.
            pipeline::report_progress(
                decoded,
                self.window.start_ns,
                self.length_ns,
                &self.progress,
                self.pass,
                self.passes,
            );
        }
        decoded
            .link(into)
            .map_err(|_| gst::glib::bool_error!("decoded frames did not link"))?;
        // The output begins at the range's start; the offset applies past the cut's probe.
        let shift = i64::try_from(self.window.start_ns).unwrap_or(i64::MAX);
        into.set_offset(-shift);
        Ok(())
    }

    fn x264(&self) -> Result<gst::Element, BranchError> {
        let encoder = elements::make("x264enc")?;
        encoder.set_property("threads", X264_THREADS);
        encoder.set_property("rc-lookahead", X264_LOOKAHEAD_FRAMES);
        encoder.set_property_from_str("speed-preset", "medium");
        match self.settings.video {
            VideoRate::TwoPass { bps } => {
                let kbps = u32::try_from(bps.div_ceil(1_000)).unwrap_or(u32::MAX);
                encoder.set_property("bitrate", kbps.clamp(1, X264_MOST_KBPS));
                encoder
                    .set_property_from_str("pass", if self.analysis() { "pass1" } else { "pass2" });
                encoder.set_property("multipass-cache-file", &self.stats);
            }
            VideoRate::Quality { crf } => {
                encoder.set_property_from_str("pass", "qual");
                encoder.set_property("quantizer", u32::from(crf).min(X264_MOST_QUANTIZER));
            }
            _ => return Err(BranchError::Unsupported("an unknown rate control")),
        }
        Ok(encoder)
    }
}

/// Links `from` into `to`: the muxer's request pad named by `template`, or `to` itself when it
/// is a sink with one fixed pad (the analysis pass's fake sink).
fn link_into(
    from: &gst::Element,
    to: &gst::Element,
    template: &str,
) -> Result<(), gst::glib::BoolError> {
    let Some(requested) = to.request_pad_simple(template) else {
        return from.link(to);
    };
    from.static_pad("src")
        .ok_or_else(elements::missing_pad)?
        .link(&requested)
        .map(|_| ())
        .map_err(|_| gst::glib::bool_error!("a stream did not link into the muxer"))
}
