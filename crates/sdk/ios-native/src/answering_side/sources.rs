//! What the other people of a test's call sound and look like, as RTP packets. All of it is made up.

use gstreamer::{self as gst, prelude::*};
use papo_test_server::PictureAssignment;
use std::sync::{
    Arc,
    atomic::{AtomicU32, Ordering},
};

const RTP_HEADER_BYTES: usize = 12;

/// Whether a picture is watched, and the CSRC that the caller lets its packets in with.
#[derive(Clone, Default)]
struct Marks(Arc<AtomicU32>);

impl Marks {
    /// None stops the picture.
    fn set(&self, assignment: Option<u32>) {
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

/// What tells the cameras apart, in the order in which they are first watched. The last one is for
/// everybody after that.
const CAMERAS: [&str; 6] = [
    "ball",
    "smpte",
    "pinwheel",
    "checkers-8",
    "spokes",
    "smpte100",
];
/// As from a phone that is held upright, which no camera here is.
const SCREEN: &str = "circular";

/// Who shows what. A picture is somebody's and stays the same on whichever track it comes.
#[derive(Default)]
pub struct Looks {
    /// User IDs, each at the place of its picture.
    cameras: Vec<String>,
}

impl Looks {
    fn pattern(&mut self, shown: &PictureAssignment) -> &'static str {
        if shown.is_screen {
            return SCREEN;
        }
        let known = self.cameras.iter().position(|id| *id == shown.publisher);
        let place = known.unwrap_or_else(|| {
            self.cameras.push(shown.publisher.clone());
            self.cameras.len() - 1
        });
        CAMERAS[place.min(CAMERAS.len() - 1)]
    }
}

/// What one track shows: a small moving picture, which runs all the time and is sent while somebody
/// watches.
pub struct Picture {
    source: gst::Element,
    size: gst::Element,
    marks: Marks,
}

impl Picture {
    /// Sends what `shown` says from now on, and nothing without it. Whoever begins to watch waits a
    /// second at most for a whole picture.
    pub fn show(&self, shown: Option<&PictureAssignment>, looks: &mut Looks) {
        if let Some(shown) = shown {
            self.size.set_property("caps", size(shown.is_screen));
            self.source
                .set_property_from_str("pattern", looks.pattern(shown));
        }
        self.marks.set(shown.map(|shown| shown.csrc));
    }
}

fn size(is_screen: bool) -> gst::Caps {
    let (width_px, height_px) = if is_screen { (180, 320) } else { (320, 180) };
    gst::Caps::builder("video/x-raw")
        .field("width", width_px)
        .field("height", height_px)
        .field("framerate", gst::Fraction::new(15, 1))
        .build()
}

/// A picture in packets of `caps`, which have a payload type, and the way to say what it shows.
pub fn picture(caps: &gst::Caps) -> Option<(gst::Bin, Picture)> {
    let payload = payload(caps)?;
    let bin = bin(&format!(
        "videotestsrc is-live=true name=source ! capsfilter name=size \
         ! vp8enc deadline=1 cpu-used=8 keyframe-max-dist=15 target-bitrate=200000 \
         ! rtpvp8pay pt={payload} ! capsfilter caps=\"{caps}\""
    ))?;
    let marks = Marks::default();
    let picture = Picture {
        source: bin.by_name("source")?,
        size: bin.by_name("size")?,
        marks: marks.clone(),
    };
    picture.size.set_property("caps", size(false));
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
    Some((bin, picture))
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
