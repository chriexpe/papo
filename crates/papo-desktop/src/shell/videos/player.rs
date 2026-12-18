//! One live pipeline or pending open per media key. The viewer and
//! timeline supply the desired state and frame size, never separate streams.

use super::{Live, Opening, Shell, Videos};
use crate::media_store::MediaKey;
use crate::playback::{Player, PlayerSetup, PlayerState};
use crate::video_store::{Desired, VideoView};
use crate::video_surface::SurfaceSink;
use std::collections::HashMap;
use std::sync::Arc;

impl Videos {
    /// Suspension can keep a live or pending player. Returning to a channel
    /// with only its last frame left must not open a new stream until Play.
    pub(in crate::shell) fn inline_targets(
        &self,
        scrub: Option<MediaKey>,
    ) -> HashMap<MediaKey, Desired> {
        self.store.desired_keeping(|key| {
            scrub == Some(key) || self.players.contains_key(&key) || self.opening.contains_key(&key)
        })
    }

    /// What views read. Playing is intent, loading is the actual pipeline state.
    pub(crate) fn view(&self) -> VideoView {
        let loading = self.opening.keys().copied().chain(
            self.players
                .iter()
                .filter_map(|(&key, live)| live.loading.then_some(key)),
        );
        self.store
            .view()
            .at_positions(&self.positions)
            .loading(loading)
    }

    pub(in crate::shell) fn status(&self, key: MediaKey) -> Option<crate::playback::PlayerStatus> {
        self.players.get(&key).map(|live| live.player.status())
    }

    pub(in crate::shell) fn resize(&mut self, key: MediaKey, box_px: [u32; 2]) {
        if let Some(live) = self.players.get_mut(&key)
            && live.box_px != Some(box_px)
        {
            // GStreamer can accept a new size only once its video branch exists.
            if !live.loading {
                live.player.set_frame_box(box_px);
            }
            live.box_px = Some(box_px);
        }
    }

    /// Explicit seeks still apply when playback has advanced past an
    /// earlier seek to exactly the same timestamp.
    pub(in crate::shell) fn seek(&mut self, key: MediaKey, position_ms: u64) {
        if let Some(live) = self.players.get_mut(&key) {
            live.player.seek(position_ms);
            live.applied.start_ms = position_ms;
            self.positions.insert(key, position_ms);
        }
    }

    pub(in crate::shell) fn set_volume(&self, volume: f32) {
        for live in self.players.values() {
            live.player.set_volume(volume);
        }
    }

    pub(in crate::shell) fn return_inline(&mut self, key: MediaKey, fallback_ms: u64, muted: bool) {
        let position_ms = self.status(key).map_or(fallback_ms, |s| s.position_ms);
        self.store.set_in_viewer(None, Some(position_ms));
        if let Some(live) = self.players.get_mut(&key) {
            // A position sampled from this very player is already applied.
            live.applied.start_ms = position_ms;
            self.positions.insert(key, position_ms);
            self.store.resume_inline(key, muted);
            if let Some(box_px) = self.store.frame_box(key) {
                self.resize(key, box_px);
            }
        }
    }

    pub(in crate::shell) fn begin_open(
        &mut self,
        key: MediaKey,
        serial: u64,
        box_px: Option<[u32; 2]>,
    ) -> tokio_util::sync::CancellationToken {
        let stop = tokio_util::sync::CancellationToken::new();
        self.opening.insert(
            key,
            Opening {
                serial,
                box_px,
                _stop: stop.clone().drop_guard(),
            },
        );
        stop
    }
}

impl Shell {
    /// Opens, steers and lets go of players as the store wants them now.
    pub(in crate::shell) fn reconcile_videos(&mut self) {
        self.reconcile_with_scrub(None);
    }

    pub(super) fn reconcile_with_scrub(&mut self, scrub: Option<MediaKey>) {
        // What plays may change: the clock is read at the next poll.
        self.videos.next_clock_s = None;
        // Autoplay videos as set now (a switch in Settings takes effect at once).
        let autoplay = self
            .conversations
            .settings()
            .autoplays_videos(self.videos.reduced_motion);
        self.videos.store.set_autoplay(autoplay);
        let mut desired = self.videos.inline_targets(scrub);
        if let Some(video) = &self.viewer_video
            && video.failure().is_none()
            && (!self.videos.store.probe_pending(video.key)
                || self.videos.players.contains_key(&video.key)
                || self.videos.opening.contains_key(&video.key))
        {
            desired.insert(video.key, video.target);
            self.videos.resize(video.key, self.viewer_frame_px());
        }
        let gone: Vec<MediaKey> = self
            .videos
            .players
            .keys()
            .filter(|key| !desired.contains_key(key))
            .copied()
            .collect();
        for key in gone {
            if let Some(live) = self.videos.players.remove(&key) {
                let position_ms = live.player.status().position_ms;
                self.videos.store.released(key, position_ms);
                self.videos.positions.remove(&key);
            }
            if self.videos.seeking.is_some_and(|(at, _)| at == key) {
                self.videos.seeking = None;
            }
        }
        self.videos
            .opening
            .retain(|key, _| desired.contains_key(key));
        let volume = self.videos.volume.get();
        for (key, want) in desired {
            if let Some(live) = self.videos.players.get_mut(&key) {
                steer(live, want);
            } else if !self.videos.opening.contains_key(&key) {
                self.open_video(key, want, volume);
            }
        }
    }

    /// Opens a player for video `key`, from its original in the SDK's cache.
    fn open_video(&mut self, key: MediaKey, want: Desired, volume: f32) {
        let (Some(sdk), Some(source)) = (self.sdk.clone(), key.whole_source()) else {
            return;
        };
        self.videos.serial += 1;
        let serial = self.videos.serial;
        let surface = self.videos.surface(key);
        let engine = Arc::clone(&self.videos.engine);
        let frame_px = if self.viewer_video.as_ref().is_some_and(|v| v.key == key) {
            Some(self.viewer_frame_px())
        } else {
            self.videos.store.frame_box(key)
        };
        let stop = self.videos.begin_open(key, serial, frame_px);
        let updates = sdk.updates();
        sdk.run(move |client| async move {
            let bytes = tokio::select! {
                biased;
                () = stop.cancelled() => return,
                result = crate::shell::video_bytes::streamed(&client, key.account, source) => result,
            };
            let changed_updates = updates.clone();
            let changed: crate::playback::Changed = Arc::new(move || {
                changed_updates.send(move |shell| shell.video_changed(key, serial));
            });
            let player = bytes.map(|bytes| {
                engine.open(
                    bytes,
                    PlayerSetup {
                        frame_px,
                        playing: want.playing,
                        start_ms: want.start_ms,
                        muted: want.muted,
                        volume,
                        looping: want.looping,
                    },
                    Some(Arc::new(SurfaceSink::new(surface))),
                    changed,
                )
            });
            updates.send(move |shell| {
                shell.video_opened(key, serial, want, player);
                true
            });
        });
    }

    /// A player for video `key` opened, or its bytes couldn't be read (`failure`).
    pub(in crate::shell) fn video_opened(
        &mut self,
        key: MediaKey,
        serial: u64,
        applied: Desired,
        player: Result<Box<dyn Player>, crate::playback::PlaybackFailure>,
    ) {
        if self.videos.opening.get(&key).map(|opening| opening.serial) != Some(serial) {
            // No longer wanted, or superseded: dropping it stops it.
            return;
        }
        let box_px = self
            .videos
            .opening
            .remove(&key)
            .and_then(|opening| opening.box_px);
        match player {
            Ok(player) => {
                let status = player.status();
                if let Some(video) = self.viewer_video.as_mut().filter(|video| video.key == key) {
                    video.update_status(status);
                }
                if let PlayerState::Failed(failure) = status.state {
                    self.video_failed(key, failure);
                    self.reconcile_videos();
                    return;
                }
                player.set_volume(self.videos.volume.get());
                self.videos.players.insert(
                    key,
                    Live {
                        player,
                        applied,
                        loading: status.state == PlayerState::Loading,
                        serial,
                        box_px,
                    },
                );
            }
            Err(failure) => self.video_failed(key, failure),
        }
        // The store may have moved on while it opened.
        self.reconcile_videos();
    }

    fn video_failed(&mut self, key: MediaKey, failure: crate::playback::PlaybackFailure) {
        if let Some(video) = self.viewer_video.as_mut().filter(|video| video.key == key) {
            video.status.state = PlayerState::Failed(failure);
        }
        self.videos.store.player_failed(key, failure);
    }

    /// Video `key`'s player (`serial`) changed: it ended or failed. Returns whether views
    /// change.
    fn video_changed(&mut self, key: MediaKey, serial: u64) -> bool {
        let Some(live) = self
            .videos
            .players
            .get_mut(&key)
            .filter(|live| live.serial == serial)
        else {
            return false;
        };
        let status = live.player.status();
        if let Some(video) = self.viewer_video.as_mut().filter(|video| video.key == key) {
            video.update_status(status);
        }
        let state = status.state;
        if live.loading && matches!(state, PlayerState::Playing | PlayerState::Paused) {
            live.loading = false;
            if let Some(box_px) = live.box_px {
                live.player.set_frame_box(box_px);
            }
        }
        match state {
            PlayerState::Ended => self.videos.store.ended(key),
            PlayerState::Failed(failure) => self.video_failed(key, failure),
            PlayerState::Loading | PlayerState::Paused | PlayerState::Playing => return true,
        }
        self.reconcile_videos();
        true
    }
}

/// Tells `live` what `want` changed.
fn steer(live: &mut Live, want: Desired) {
    let applied = live.applied;
    if want.muted != applied.muted {
        live.player.set_muted(want.muted);
    }
    if want.looping != applied.looping {
        live.player.set_looping(want.looping);
    }
    // A seek made while its player was opening reaches it now.
    if want.start_ms != applied.start_ms {
        live.player.seek(want.start_ms);
    }
    if want.playing != applied.playing {
        if want.playing {
            live.player.play();
        } else {
            live.player.pause();
        }
    }
    live.applied = want;
}
