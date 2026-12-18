//! Timing and lifecycle guarantees for media routed through a call.
use super::*;

fn ms(value: u64) -> gst::ClockTime {
    gst::ClockTime::from_mseconds(value)
}

#[test]
fn the_first_sound_has_the_full_mixer_lead() {
    assert_eq!(next_start(ms(1_000), ms(0), None), (ms(1_140), true));
}

#[test]
fn sound_handed_over_on_time_follows_the_last_buffer_exactly() {
    // A little early or late on the player's thread: still back to back.
    assert_eq!(
        next_start(ms(1_018), ms(0), Some(ms(1_160))),
        (ms(1_160), false)
    );
    assert_eq!(
        next_start(ms(1_004), ms(0), Some(ms(1_160))),
        (ms(1_160), false)
    );
}

#[test]
fn a_pause_or_seek_starts_a_new_run() {
    // The call went on without it.
    assert_eq!(
        next_start(ms(3_000), ms(0), Some(ms(1_160))),
        (ms(3_140), true)
    );
}

#[test]
fn late_sound_starts_its_run_at_its_own_moment() {
    // After a 200 ms stall: stamped where it belonged, the overdue part is dropped.
    assert_eq!(
        next_start(ms(3_000), ms(200), Some(ms(2_800))),
        (ms(2_940), true)
    );
}

#[test]
fn sound_handed_over_early_stays_in_its_run() {
    // The call's latency grew: the sink takes sound that much earlier, for a moment.
    assert_eq!(
        next_start(ms(900), ms(0), Some(ms(1_160))),
        (ms(1_160), false)
    );
}

#[test]
fn a_late_callback_keeps_all_queued_pcm_ahead_of_the_mixer() {
    let (first, _) = next_start(ms(1_000), ms(0), None);
    let now = ms(1_160);
    let (second, reset) = next_start(now, ms(120), Some(first + ms(40)));
    assert!(!reset);
    assert_eq!(second, first + ms(40));
    assert!(second >= now + ms(10));
}

#[test]
fn a_closed_call_takes_no_new_input() {
    gst::init().unwrap();
    let graph = gst::Pipeline::new();
    let mixer = element("audiomixer").unwrap();
    graph.add(&mixer).unwrap();
    let inputs = CallInputs::new(&graph, &mixer);
    let (key, _) = inputs.open_input().unwrap();
    assert_eq!(mixer.num_sink_pads(), 1);
    inputs.close_input(key);
    assert_eq!(mixer.num_sink_pads(), 0);
    inputs.open_input().unwrap();
    inputs.close();
    assert_eq!(mixer.num_sink_pads(), 0);
    assert_eq!(inputs.open_input().err(), Some(Refusal::Closed));
}

/// Plays a tone into a sink for `inputs`' call for a moment: how many refusals its bus
/// heard, and whether it still plays.
fn refusals_while_playing(inputs: Arc<CallInputs>) -> (usize, bool) {
    let player = gst::Pipeline::new();
    let tone = element("audiotestsrc").unwrap();
    let (sink, _) = handoff_sink(inputs).unwrap();
    player.add_many([&tone, &sink]).unwrap();
    tone.link(&sink).unwrap();
    player.set_state(gst::State::Playing).unwrap();
    let bus = player.bus().unwrap();
    let mut refusals = 0;
    let until = std::time::Instant::now() + std::time::Duration::from_millis(300);
    while let Some(wait) = until.checked_duration_since(std::time::Instant::now()) {
        let wait = gst::ClockTime::from_nseconds(u64::try_from(wait.as_nanos()).unwrap());
        if let Some(message) = bus.timed_pop(wait) {
            assert!(!matches!(message.view(), gst::MessageView::Error(_)));
            refusals += usize::from(crate::call_sink_refused(&message));
        }
    }
    let playing = player.current_state() == gst::State::Playing;
    player.set_state(gst::State::Null).unwrap();
    (refusals, playing)
}

#[test]
fn a_call_that_can_t_take_the_sound_says_so_once_and_the_player_plays_on() {
    gst::init().unwrap();
    let graph = gst::Pipeline::new();
    // No inputs to give: what a failed attach looks like.
    let not_a_mixer = element("fakesink").unwrap();
    graph.add(&not_a_mixer).unwrap();
    let inputs = CallInputs::new(&graph, &not_a_mixer);
    assert_eq!(refusals_while_playing(inputs), (1, true));
}

#[test]
fn a_stopping_call_refuses_quietly() {
    gst::init().unwrap();
    let graph = gst::Pipeline::new();
    let mixer = element("audiomixer").unwrap();
    graph.add(&mixer).unwrap();
    let inputs = CallInputs::new(&graph, &mixer);
    inputs.close();
    assert_eq!(refusals_while_playing(inputs), (0, true));
}

#[test]
fn a_sink_takes_sound_the_call_s_latency_ahead() {
    gst::init().unwrap();
    let graph = gst::Pipeline::new();
    let mixer = element("audiomixer").unwrap();
    graph.add(&mixer).unwrap();
    let inputs = CallInputs::new(&graph, &mixer);
    inputs.set_latency(ms(130));
    let bin = handoff_sink(Arc::clone(&inputs))
        .unwrap()
        .0
        .downcast::<gst::Bin>()
        .unwrap();
    let sink = bin
        .iterate_elements()
        .into_iter()
        .filter_map(Result::ok)
        .find(|element| element.is::<gst_app::AppSink>())
        .unwrap();
    let sink = sink.downcast::<gst_app::AppSink>().unwrap();
    assert_eq!(sink.render_delay(), ms(130) + MIXER_LEAD);
}
