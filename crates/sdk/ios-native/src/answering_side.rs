//! The other people of a test's call: takes the media of the loopback server's voice rooms over,
//! answers every caller and keeps their calls apart. What one caller hears and sees is
//! `line.rs`'s and `sources.rs`'s; who is in a room and whose picture is wanted is the server's.

mod line;
mod sources;

use line::Line;
use papo_test_server::{TestServer, VoiceCaller, VoiceMediaEvent};
use std::{collections::HashMap, sync::Arc};
use tokio::sync::mpsc;

/// An address where a caller reaches this side, and the index of its SDP media line.
type OwnCandidate = (VoiceCaller, u32, String);

/// Answers calls until `server` goes away. Drop the future to hang up on everybody. A caller who
/// cannot be answered is reported on stderr and stays without media.
///
/// `server` announces the one codec that this side has, and no ICE servers: both ends are on one
/// machine.
pub async fn answer_calls(server: Arc<TestServer>) {
    server.set_voice_video_codec("vp8").await;
    server.set_ice_servers(Vec::new()).await;
    let mut events = server.take_over_voice_media().await;
    let (own_candidates, mut candidates) = mpsc::unbounded_channel::<OwnCandidate>();
    let mut lines = HashMap::new();
    loop {
        tokio::select! {
            event = events.recv() => match event {
                Some(event) => react(&server, &mut lines, &own_candidates, event).await,
                None => return,
            },
            Some((caller, index, candidate)) = candidates.recv() => {
                server.send_voice_candidate(&caller, &candidate, index).await;
            }
        }
    }
}

async fn react(
    server: &TestServer,
    lines: &mut HashMap<VoiceCaller, Line>,
    own_candidates: &mpsc::UnboundedSender<OwnCandidate>,
    event: VoiceMediaEvent,
) {
    match event {
        VoiceMediaEvent::Offer { caller, sdp } => {
            let answer = match lines.get_mut(&caller) {
                Some(line) => line.answer_again(&sdp).await,
                None => match Line::pick_up(&sdp, tell(own_candidates, &caller)).await {
                    Ok((line, answer)) => {
                        lines.insert(caller.clone(), line);
                        Ok(answer)
                    }
                    Err(failure) => Err(failure),
                },
            };
            match answer {
                Ok(answer) => server.answer_voice(&caller, &answer).await,
                Err(failure) => eprintln!("the test's call is not answered: {failure:?}"),
            }
        }
        VoiceMediaEvent::Candidate {
            caller,
            candidate,
            line: index,
        } => {
            if let Some(line) = lines.get(&caller) {
                line.reach(index, &candidate);
            }
        }
        VoiceMediaEvent::Pictures {
            caller,
            assignments,
        } => {
            if let Some(line) = lines.get_mut(&caller) {
                line.show(&assignments);
            }
        }
        VoiceMediaEvent::Left { caller } => {
            lines.remove(&caller);
        }
        _ => {}
    }
}

fn tell(
    own_candidates: &mpsc::UnboundedSender<OwnCandidate>,
    caller: &VoiceCaller,
) -> impl Fn(u32, String) + Send + Sync + 'static {
    let own_candidates = own_candidates.clone();
    let caller = caller.clone();
    move |index, candidate| {
        // Nobody listens any more once the call is over.
        let _ = own_candidates.send((caller.clone(), index, candidate));
    }
}
