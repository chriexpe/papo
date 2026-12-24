//! The Simulator proof's synthetic call, on the host's own `GStreamer`: a failure here is the
//! engine's or the check's, not the iOS image's.

#[test]
fn the_engine_opens_a_microphone_offers_gathers_a_candidate_and_drains() {
    assert_eq!(papo_sdk_ios::papo_ios_call_proof(), 0);
}
