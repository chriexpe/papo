//! One caller's connection: the SDP answers, the tracks they name and the ICE candidates.

use super::sources::{self, Looks, Picture};
use gstreamer::{self as gst, prelude::*};
use gstreamer_sdp::{SDPMediaRef, SDPMessage};
use gstreamer_webrtc::{
    WebRTCRTPTransceiver, WebRTCRTPTransceiverDirection, WebRTCSDPType, WebRTCSessionDescription,
};
use papo_test_server::PictureAssignment;
use std::{sync::Mutex, time::Duration};

/// One voice is enough to hear that somebody is there.
const VOICES: usize = 1;
const PICTURES: usize = 3;
/// How long `GStreamer` may take for each step, on a runner that also runs the Simulator.
const PATIENCE: Duration = Duration::from_secs(20);

/// Why a caller gets no answer.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    /// An element of `GStreamer` is missing or refuses to run.
    Media,
    /// The offer cannot be read, or has no line for something this side sends.
    Offer,
    /// `webrtcbin` does not take the offer or makes no answer.
    Negotiation,
}

/// Hangs up when dropped.
pub struct Line {
    pipeline: gst::Pipeline,
    webrtc: gst::Element,
    /// For the picture track `N` at `N`.
    pictures: Vec<Picture>,
    looks: Looks,
}

impl Line {
    /// Answers the first offer. `tell` gets this side's candidates, with the index of their line.
    pub async fn pick_up(
        offer: &str,
        tell: impl Fn(u32, String) + Send + Sync + 'static,
    ) -> Result<(Self, String), Failure> {
        let offer = parsed(offer)?;
        let webrtc = gst::ElementFactory::make("webrtcbin")
            .property_from_str("bundle-policy", "max-bundle")
            .build()
            .map_err(|_| Failure::Media)?;
        let mut line = Self {
            pipeline: gst::Pipeline::new(),
            webrtc,
            pictures: Vec::new(),
            looks: Looks::default(),
        };
        line.prepare(tell)?;
        let sends = line.send_lines(&offer)?;
        line.take(offer).await?;
        let mut tracks = Vec::new();
        for send in sends {
            let source = match send.kind {
                Kind::Voice => sources::voice(&send.caps),
                Kind::Picture => sources::picture(&send.caps).map(|(source, picture)| {
                    line.pictures.push(picture);
                    source
                }),
            };
            let source = source.ok_or(Failure::Media)?;
            line.pipeline.add(&source).map_err(|_| Failure::Media)?;
            let sound_or_picture = source.static_pad("src").ok_or(Failure::Media)?;
            sound_or_picture
                .link(&send.pad)
                .map_err(|_| Failure::Media)?;
            tracks.push(send.pad);
        }
        line.pipeline
            .set_state(gst::State::Playing)
            .map_err(|_| Failure::Media)?;
        formats_are_known(&tracks).await?;
        let answer = line.answer().await?;
        Ok((line, answer))
    }

    /// Answers a later offer, as when the caller turns the camera on.
    pub async fn answer_again(&mut self, offer: &str) -> Result<String, Failure> {
        self.take(parsed(offer)?).await?;
        self.answer().await
    }

    /// The caller may be reached there.
    pub fn reach(&self, index: u32, candidate: &str) {
        self.webrtc
            .emit_by_name::<()>("add-ice-candidate", &[&index, &candidate]);
    }

    /// Sends the pictures that the caller watches, each on its track.
    pub fn show(&mut self, assignments: &[Option<PictureAssignment>]) {
        for (track, picture) in self.pictures.iter().enumerate() {
            let shown = assignments.get(track).and_then(Option::as_ref);
            picture.show(shown, &mut self.looks);
        }
    }

    fn prepare(&self, tell: impl Fn(u32, String) + Send + Sync + 'static) -> Result<(), Failure> {
        self.pipeline
            .add(&self.webrtc)
            .map_err(|_| Failure::Media)?;
        self.webrtc
            .connect("on-ice-candidate", false, move |values| {
                let index = values.get(1)?.get().ok()?;
                let candidate = values.get(2)?.get::<String>().ok()?;
                if !candidate.trim().is_empty() {
                    tell(index, candidate);
                }
                None
            });
        let pipeline = self.pipeline.downgrade();
        self.webrtc.connect_pad_added(move |_, pad| {
            if let Some(pipeline) = pipeline.upgrade()
                && pad.direction() == gst::PadDirection::Src
            {
                discard(&pipeline, pad);
            }
        });
        self.pipeline
            .set_state(gst::State::Ready)
            .map(|_| ())
            .map_err(|_| Failure::Media)
    }

    /// Asks for the lines this side sends on: the first ones that the caller only receives on.
    /// Before the offer is set, so that `webrtcbin` finds them for it.
    fn send_lines(&self, offer: &SDPMessage) -> Result<Vec<SendLine>, Failure> {
        let microphone = offer.media(0).and_then(|media| Kind::Voice.caps(media));
        self.webrtc
            .emit_by_name::<Option<WebRTCRTPTransceiver>>(
                "add-transceiver",
                &[
                    &WebRTCRTPTransceiverDirection::Recvonly,
                    &microphone.ok_or(Failure::Offer)?,
                ],
            )
            .ok_or(Failure::Negotiation)?;
        let (mut voices, mut pictures) = (VOICES, PICTURES);
        let mut lines = Vec::new();
        for (index, media) in offer.medias().enumerate() {
            let left = match Kind::of(media) {
                Some(Kind::Voice) => &mut voices,
                Some(Kind::Picture) => &mut pictures,
                None => continue,
            };
            if media.attribute_val("recvonly").is_none() || *left == 0 {
                continue;
            }
            *left -= 1;
            lines.push(self.send_line(index, media)?);
        }
        Ok(lines)
    }

    fn send_line(&self, index: usize, media: &SDPMediaRef) -> Result<SendLine, Failure> {
        let kind = Kind::of(media).ok_or(Failure::Offer)?;
        let caps = kind.caps(media).ok_or(Failure::Offer)?;
        let pad = self
            .webrtc
            .request_pad_simple(&format!("sink_{index}"))
            .ok_or(Failure::Negotiation)?;
        let transceiver = pad.property::<WebRTCRTPTransceiver>("transceiver");
        transceiver.set_codec_preferences(Some(&caps));
        transceiver.set_direction(WebRTCRTPTransceiverDirection::Sendonly);
        Ok(SendLine { kind, caps, pad })
    }

    async fn take(&self, offer: SDPMessage) -> Result<(), Failure> {
        let offer = WebRTCSessionDescription::new(WebRTCSDPType::Offer, offer);
        kept(|promise| {
            self.webrtc
                .emit_by_name::<()>("set-remote-description", &[&offer, promise]);
        })
        .await
        .map(|_| ())
    }

    async fn answer(&self) -> Result<String, Failure> {
        let reply = kept(|promise| {
            self.webrtc
                .emit_by_name::<()>("create-answer", &[&None::<gst::Structure>, promise]);
        })
        .await?;
        let answer = reply
            .and_then(|reply| reply.get::<WebRTCSessionDescription>("answer").ok())
            .ok_or(Failure::Negotiation)?;
        kept(|promise| {
            self.webrtc
                .emit_by_name::<()>("set-local-description", &[&answer, promise]);
        })
        .await?;
        let mut answer = answer.sdp().to_owned();
        name_tracks(&mut answer);
        answer.as_text().map_err(|_| Failure::Negotiation)
    }
}

impl Drop for Line {
    fn drop(&mut self) {
        let _ = self.pipeline.set_state(gst::State::Null);
    }
}

struct SendLine {
    kind: Kind,
    caps: gst::Caps,
    pad: gst::Pad,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    Voice,
    Picture,
}

impl Kind {
    fn of(media: &SDPMediaRef) -> Option<Self> {
        match media.media()? {
            "audio" => Some(Self::Voice),
            "video" => Some(Self::Picture),
            _ => None,
        }
    }

    /// How packets of this kind look on `media`, with the payload type that the caller gave it.
    fn caps(self, media: &SDPMediaRef) -> Option<gst::Caps> {
        let (name, codec, clock_rate) = match self {
            Self::Voice => ("audio", "OPUS", 48_000),
            Self::Picture => ("video", "VP8", 90_000),
        };
        let payload = media.formats().find_map(|format| {
            let payload = format.parse::<i32>().ok()?;
            let caps = media.caps_from_media(payload)?;
            let is_it = caps.structure(0)?.get::<&str>("encoding-name").ok()? == codec;
            is_it.then_some(payload)
        })?;
        Some(
            gst::Caps::builder("application/x-rtp")
                .field("media", name)
                .field("encoding-name", codec)
                .field("payload", payload)
                .field("clock-rate", clock_rate)
                .build(),
        )
    }
}

fn parsed(offer: &str) -> Result<SDPMessage, Failure> {
    SDPMessage::parse_buffer(offer.as_bytes()).map_err(|_| Failure::Offer)
}

/// Names what this side sends as the backend does, which is how the caller finds it: `papo-audio-N`
/// and `papo-video-N`, in the order of the lines.
fn name_tracks(answer: &mut SDPMessage) {
    let (mut voices, mut pictures) = (0, 0);
    for media in answer.medias_mut() {
        let (name, next) = match Kind::of(media) {
            Some(Kind::Voice) => ("papo-audio", &mut voices),
            Some(Kind::Picture) => ("papo-video", &mut pictures),
            None => continue,
        };
        if media.attribute_val("sendonly").is_none() {
            continue;
        }
        while let Some(index) = media.attributes().position(|line| line.key() == "msid") {
            let Ok(index) = u32::try_from(index) else {
                break;
            };
            if media.remove_attribute(index).is_err() {
                break;
            }
        }
        media.add_attribute("msid", Some(&format!("{name} {name}-{next}")));
        *next += 1;
    }
}

fn discard(pipeline: &gst::Pipeline, pad: &gst::Pad) {
    let sink = gst::ElementFactory::make("fakesink")
        .property("sync", false)
        .property("async", false)
        .build();
    let Ok(sink) = sink else { return };
    if pipeline.add(&sink).is_ok()
        && sink.sync_state_with_parent().is_ok()
        && let Some(input) = sink.static_pad("sink")
    {
        let _ = pad.link(&input);
    }
}

/// Waits until every track knows what it sends; an answer made before leaves the line out.
async fn formats_are_known(tracks: &[gst::Pad]) -> Result<(), Failure> {
    let known = async {
        while tracks.iter().any(|track| track.current_caps().is_none()) {
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
    };
    tokio::time::timeout(PATIENCE, known)
        .await
        .map_err(|_| Failure::Media)
}

/// What `webrtcbin` replies to the promise that `ask` hands it.
async fn kept(ask: impl FnOnce(&gst::Promise)) -> Result<Option<gst::Structure>, Failure> {
    let (sender, reply) = tokio::sync::oneshot::channel();
    let sender = Mutex::new(Some(sender));
    let promise = gst::Promise::with_change_func(move |reply| {
        let reply = reply.map(|reply| reply.map(ToOwned::to_owned));
        if let Ok(mut sender) = sender.lock()
            && let Some(sender) = sender.take()
        {
            let _ = sender.send(reply.map_err(|_| Failure::Negotiation));
        }
    });
    ask(&promise);
    tokio::time::timeout(PATIENCE, reply)
        .await
        .map_err(|_| Failure::Negotiation)?
        .map_err(|_| Failure::Negotiation)?
}
