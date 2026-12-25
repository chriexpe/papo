//! What the other people of a test's call sound and look like, as RTP packets. All of it is made up.

use gstreamer::{self as gst, prelude::*};
use std::sync::{
    Arc,
    atomic::{AtomicU32, Ordering},
};

const RTP_HEADER_BYTES: usize = 12;

/// Whether a picture is watched, and the CSRC that the caller lets its packets in with.
#[derive(Clone, Default)]
pub struct Marks(Arc<AtomicU32>);

impl Marks {
    /// None stops the picture.
    pub fn set(&self, assignment: Option<u32>) {
        self.0.store(assignment.unwrap_or(0), Ordering::Relaxed);
    }

    /// The backend gives out no 0.
    fn get(&self) -> Option<u32> {
        match self.0.load(Ordering::Relaxed) {
            0 => None,
            assignment => Some(assignment),
        }
    }
}

/// A quiet tone in packets of `caps`, which have a payload type.
pub fn voice(caps: &gst::Caps) -> Option<gst::Bin> {
    let payload = payload(caps)?;
    bin(&format!(
        "audiotestsrc is-live=true wave=sine freq=220 volume=0.1 ! audioconvert ! audioresample \
         ! opusenc ! rtpopuspay pt={payload} ! capsfilter caps=\"{caps}\""
    ))
}

/// A small moving picture in packets of `caps`, which have a payload type. Each `track` has one of
/// its own. It runs all the time and is sent while `marks` has an assignment; whoever begins to
/// watch waits a second at most for a whole picture.
pub fn picture(caps: &gst::Caps, track: usize, marks: Marks) -> Option<gst::Bin> {
    let payload = payload(caps)?;
    let (pattern, width, height) = match track {
        0 => ("ball", 320, 180),
        1 => ("smpte", 320, 180),
        // As from a phone that is held upright.
        _ => ("circular", 180, 320),
    };
    let bin = bin(&format!(
        "videotestsrc is-live=true pattern={pattern} \
         ! video/x-raw,width={width},height={height},framerate=15/1 \
         ! vp8enc deadline=1 cpu-used=8 keyframe-max-dist=15 target-bitrate=200000 \
         ! rtpvp8pay pt={payload} ! capsfilter caps=\"{caps}\""
    ))?;
    bin.static_pad("src")?.add_probe(
        gst::PadProbeType::BUFFER | gst::PadProbeType::BUFFER_LIST,
        move |_, info| match (marks.get(), &info.data) {
            (Some(csrc), Some(gst::PadProbeData::Buffer(packet))) => {
                info.data = marked(packet, csrc).map(gst::PadProbeData::Buffer);
                gst::PadProbeReturn::Ok
            }
            (Some(csrc), Some(gst::PadProbeData::BufferList(packets))) => {
                let packets = packets.iter().filter_map(|packet| marked(packet, csrc));
                info.data = Some(gst::PadProbeData::BufferList(packets.collect()));
                gst::PadProbeReturn::Ok
            }
            _ => gst::PadProbeReturn::Drop,
        },
    );
    Some(bin)
}

fn payload(caps: &gst::Caps) -> Option<i32> {
    caps.structure(0)?.get("payload").ok()
}

fn bin(description: &str) -> Option<gst::Bin> {
    gst::parse::bin_from_description(description, true)
        .inspect_err(|error| eprintln!("the test's call has no source: {error}"))
        .ok()
}

/// `packet`, which has no CSRC, with `csrc` as its only one.
fn marked(packet: &gst::BufferRef, csrc: u32) -> Option<gst::Buffer> {
    let bytes = packet.map_readable().ok()?;
    let (header, rest) = bytes.split_at_checked(RTP_HEADER_BYTES)?;
    let mut with_mark = Vec::with_capacity(bytes.len() + 4);
    with_mark.extend_from_slice(header);
    // Its lowest four bits count the CSRCs.
    with_mark[0] |= 1;
    with_mark.extend_from_slice(&csrc.to_be_bytes());
    with_mark.extend_from_slice(rest);
    let mut marked = gst::Buffer::from_mut_slice(with_mark);
    let about = gst::BufferCopyFlags::FLAGS | gst::BufferCopyFlags::TIMESTAMPS;
    packet.copy_into(marked.get_mut()?, about, ..).ok()?;
    Some(marked)
}
