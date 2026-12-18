//! The viewer's controls and output size. The same player, stream and surface
//! follow the video between the timeline and viewer in `shell::videos`.

use rune::{NativeSurface, Tx};

use super::Shell;
use crate::design::{VIEWER_BAR_IDLE_S, VIEWER_SEEK_STEP_MS};
use crate::media_store::MediaKey;
use crate::message_media::video::VideoPress;
use crate::playback::{PlaybackFailure, PlayerState, PlayerStatus};
use crate::video_store::{Desired, Reading};

/// How often the viewer's time is drawn anew while its video plays and its bar shows, in
/// seconds.
const VIEWER_TICK_S: f64 = 0.25;

/// The viewer's video.
pub(crate) struct ViewerVideo {
    pub(crate) key: MediaKey,
    pub(crate) surface: NativeSurface,
    pub(super) target: Desired,
    /// Its state and time as last read.
    pub(crate) status: PlayerStatus,
    /// While it plays, when its bar goes (on the window's clock); none once gone.
    bar_until_s: Option<f64>,
    /// Its volume slider shows.
    pub(crate) volume_open: bool,
    /// Active pointer drag on the seek bar: the last target sent.
    seeking_ms: Option<u64>,
}

impl ViewerVideo {
    pub(super) fn update_status(&mut self, status: PlayerStatus) {
        self.status = PlayerStatus {
            duration_ms: status.duration_ms.or(self.status.duration_ms),
            ..status
        };
    }

    /// Whether the control bar shows: always while paused, else until the pointer rests.
    pub(crate) fn bar_shown(&self) -> bool {
        self.status.state != PlayerState::Playing || self.bar_until_s.is_some()
    }

    /// Why it can't play, if it can't.
    pub(crate) fn failure(&self) -> Option<PlaybackFailure> {
        match self.status.state {
            PlayerState::Failed(failure) => Some(failure),
            _ => None,
        }
    }
}

impl Shell {
    /// The viewer stepped, opened or closed: its video follows the item it shows.
    pub(super) fn follow_viewer_video(&mut self, tx: &mut Tx) {
        let item = self
            .viewer
            .as_ref()
            .and_then(crate::viewer::Viewer::item)
            .filter(|item| item.video)
            .map(|item| item.key);
        if self.viewer_video.as_ref().map(|video| video.key) == item {
            return;
        }
        self.stop_viewer_video();
        if let Some(key) = item {
            self.start_viewer_video(key, tx);
        }
    }

    /// Hand the live position back to the timeline without seeking the player.
    pub(super) fn stop_viewer_video(&mut self) {
        let Some(video) = self.viewer_video.take() else {
            return;
        };
        self.videos
            .return_inline(video.key, video.status.position_ms, video.target.muted);
        self.reconcile_videos();
    }

    fn start_viewer_video(&mut self, key: MediaKey, tx: &mut Tx) {
        // Use the last requested seek, not the sampled playback clock. A
        // change in presentation must never be interpreted as a new seek.
        let shown = self.videos.store.view().get(key).copied();
        let start_ms = shown.map_or(0, |shown| shown.position_ms);
        let state = match shown.map(|shown| shown.reading) {
            Some(Reading::Failed(failure)) => PlayerState::Failed(failure),
            _ => PlayerState::Loading,
        };
        self.videos.store.set_in_viewer(Some(key), None);
        self.viewer_video = Some(ViewerVideo {
            key,
            surface: self.videos.surface(key),
            target: Desired {
                playing: true,
                muted: false,
                looping: true,
                start_ms,
            },
            status: self.videos.status(key).unwrap_or(PlayerStatus {
                state,
                position_ms: start_ms,
                duration_ms: shown.and_then(|shown| shown.duration_ms()),
            }),
            bar_until_s: Some(tx.clock() + VIEWER_BAR_IDLE_S),
            volume_open: false,
            seeking_ms: None,
        });
        self.quiet_for_viewer();
    }

    pub(super) fn viewer_frame_px(&self) -> [u32; 2] {
        self.viewer_room.map(|side| {
            #[expect(
                clippy::cast_possible_truncation,
                clippy::cast_sign_loss,
                reason = "the room's side in device pixels"
            )]
            let px = (side * self.scale).round().max(2.0) as u32;
            px
        })
    }

    /// The viewer's video plays with sound: one sound at a time, so videos in the
    /// conversation go quiet and audio pauses.
    fn quiet_for_viewer(&mut self) {
        self.videos.store.mute_all();
        self.reconcile_videos();
        self.pause_audio();
        self.quiet_players();
    }

    /// A press on the viewer's video controls (or its keys).
    pub(crate) fn viewer_video_press(&mut self, press: VideoPress, tx: &mut Tx) {
        let Some(video) = self.viewer_video.as_mut() else {
            return;
        };
        let clock = tx.clock();
        video.bar_until_s = Some(clock + VIEWER_BAR_IDLE_S);

        match press {
            VideoPress::Play => {
                video.target.playing = true;
            }
            VideoPress::Pause => {
                video.target.playing = false;
            }
            VideoPress::Sound(on) => {
                video.target.muted = !on;
            }
            VideoPress::Seek { share, done } => {
                let Some(duration_ms) = video.status.duration_ms.filter(|&d| d > 0) else {
                    if done {
                        video.seeking_ms = None;
                    }
                    return;
                };
                #[expect(
                    clippy::cast_possible_truncation,
                    clippy::cast_sign_loss,
                    clippy::cast_precision_loss,
                    reason = "a share of a video's length"
                )]
                let position_ms = (f64::from(share.clamp(0.0, 1.0)) * duration_ms as f64) as u64;
                let same = video.seeking_ms == Some(position_ms);
                video.seeking_ms = (!done).then_some(position_ms);
                if same {
                    return;
                }
                self.videos.seek(video.key, position_ms);
                video.target.start_ms = position_ms;
                video.status.position_ms = position_ms;
            }
            VideoPress::SeekBy(by_ms) => {
                let end = video.status.duration_ms.unwrap_or(u64::MAX);
                let position_ms = video
                    .status
                    .position_ms
                    .saturating_add_signed(by_ms)
                    .min(end);
                self.videos.seek(video.key, position_ms);
                video.target.start_ms = position_ms;
                video.status.position_ms = position_ms;
            }
            VideoPress::Volume(volume) => {
                self.videos.set_volume(volume);
                if video.target.muted && volume > 0.0 {
                    video.target.muted = false;
                }
                if let Some(write) = self.videos.volume.set(volume) {
                    self.write_video_volume(write, tx);
                }
            }
            VideoPress::Viewer | VideoPress::Retry => {}
        }
        self.reconcile_videos();
        // Playing with sound now: one sound at a time.
        let sounds = self
            .viewer_video
            .as_ref()
            .is_some_and(|video| !video.target.muted && video.target.playing);
        if sounds {
            self.pause_audio();
            self.quiet_players();
        }
    }

    /// Space or K, J and L, M on the viewer's video (§14.8). Returns whether it took the key.
    pub(super) fn viewer_video_key(&mut self, typed: &str, tx: &mut Tx) -> bool {
        let Some(video) = &self.viewer_video else {
            return false;
        };
        let step = i64::try_from(VIEWER_SEEK_STEP_MS).unwrap_or(i64::MAX);
        let press = match typed {
            " " | "k" | "K" if video.target.playing => VideoPress::Pause,
            " " | "k" | "K" => VideoPress::Play,
            "j" | "J" => VideoPress::SeekBy(-step),
            "l" | "L" => VideoPress::SeekBy(step),
            "m" | "M" => VideoPress::Sound(video.target.muted),
            _ => return false,
        };
        self.viewer_video_press(press, tx);
        true
    }

    /// The pointer moved over the viewer: its video's bar shows again for 2 s. Returns whether
    /// the view changes.
    pub(crate) fn viewer_pointer_moved(&mut self, tx: &mut Tx) -> bool {
        let Some(video) = self.viewer_video.as_mut() else {
            return false;
        };
        let was = video.bar_shown();
        video.bar_until_s = Some(tx.clock() + VIEWER_BAR_IDLE_S);
        tx.wake_after(std::time::Duration::from_secs_f64(VIEWER_BAR_IDLE_S));
        !was
    }

    /// The pointer or keyboard came to (or left) the viewer's volume.
    pub(crate) fn viewer_volume_open(&mut self, on: bool) -> bool {
        let Some(video) = self.viewer_video.as_mut() else {
            return false;
        };
        let changed = video.volume_open != on;
        video.volume_open = on;
        changed
    }

    /// The window's clock: the viewer's video time, and its bar gone after a still pointer.
    /// Returns whether the view changes.
    pub(super) fn poll_viewer_video(&mut self, clock_s: f64, tx: &mut Tx) -> bool {
        let Some(video) = self.viewer_video.as_mut() else {
            return false;
        };
        let before = (video.status, video.bar_shown());
        if let Some(status) = self.videos.status(video.key) {
            video.update_status(status);
        }
        if video.bar_until_s.is_some_and(|until| until <= clock_s) {
            video.bar_until_s = None;
        }
        if video.status.state == PlayerState::Playing {
            let wait_s = video.bar_until_s.map_or(1.0 - clock_s.fract(), |until| {
                (until - clock_s).min(VIEWER_TICK_S)
            });
            tx.wake_after(std::time::Duration::from_secs_f64(wait_s.max(0.05)));
        }
        (video.status, video.bar_shown()) != before
    }

    /// The window went off screen or came back: video and audio follow Keep playing when
    /// hidden, and the viewer's video pauses while hidden unless it includes video (it stays
    /// paused when the window returns).
    pub(super) fn video_window_shown(&mut self, shown: bool, tx: &mut Tx) {
        self.media_window_rules();
        let keeps_video = self.conversations.settings().keep_playing.video();
        let playing = self
            .viewer_video
            .as_ref()
            .is_some_and(|video| video.target.playing);
        if !shown && playing && !keeps_video {
            self.viewer_video_press(VideoPress::Pause, tx);
        }
    }
}
