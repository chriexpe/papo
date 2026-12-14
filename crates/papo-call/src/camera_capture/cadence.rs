//! Discard excess frames from high-rate sources before scaling and segmentation.
//! The downstream videorate may repeat processed pictures for both camera consumers.

use super::{FRAMES_PER_SECOND, MediaResult, element, filter, queue};
use gst::prelude::*;
use gstreamer as gst;

// A drop-only videorate at 30 fps drops a frame when timestamps rounded to
// 33,333,333 ns land just before its next slot. Only add it for fast-only cameras.
fn needs_limit(caps: &gst::CapsRef) -> bool {
    let normal = gst::Caps::builder("video/x-raw")
        .field(
            "framerate",
            gst::FractionRange::new(
                gst::Fraction::new(0, 1),
                gst::Fraction::new(FRAMES_PER_SECOND, 1),
            ),
        )
        .any_features()
        .build();
    !caps.is_empty() && !caps.can_intersect(&normal)
}

pub(super) fn capture_chain(
    source: &gst::Element,
    offered: &gst::CapsRef,
    tee: &gst::Element,
    raw: &gst::Caps,
) -> MediaResult<(gst::Element, Vec<gst::Element>)> {
    let mut chain = vec![source.clone(), queue(2, 0)?];
    if needs_limit(offered) {
        let limit = element("videorate")?;
        limit.set_property("max-rate", FRAMES_PER_SECOND);
        limit.set_property("drop-only", true);
        chain.push(limit);
    }
    let rate = element("videorate")?;
    chain.extend([
        element("videoconvert")?,
        element("videoscale")?,
        rate.clone(),
        filter(raw)?,
        tee.clone(),
    ]);
    Ok((rate, chain))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_fast_only_sources_need_a_drop_stage() {
        crate::init_gstreamer().unwrap();
        let fixed = |fps| {
            gst::Caps::builder("video/x-raw")
                .field("framerate", gst::Fraction::new(fps, 1))
                .build()
        };
        for fps in [0, 5, 15, 30] {
            assert!(!needs_limit(&fixed(fps)));
        }
        let mut choices = fixed(60);
        assert!(needs_limit(&choices));
        choices.make_mut().append(fixed(30));
        assert!(!needs_limit(&choices));
        assert!(!needs_limit(&gst::Caps::new_any()));
    }
}
