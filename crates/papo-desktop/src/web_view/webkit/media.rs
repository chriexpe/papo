//! A provider page's sound, mute and full screen on macOS, through two scripts every frame runs
//! at its start (from the earlier port, checked on a Mac). `player.js`, in Papo's own content
//! world where the page can't reach it, says whether the frame's audio and video sound and mutes
//! them on Papo's word. `fullscreen.js`, in the page's world, turns the provider's full screen
//! into a request for Papo's viewer, honoured only right after the person pressed in the page.
//! `WKWebView` has no mute or "playing audio" of its own to ask.
//!
//! Owns the scripts, the frames that report, and whether the page sounds. Turning a page's
//! sound into one sound at a time is `provider_players`'.

use std::collections::{HashMap, HashSet};

use objc2::MainThreadMarker;
use objc2::MainThreadOnly;
use objc2::rc::Retained;
use objc2::runtime::{AnyObject, ProtocolObject};
use objc2_foundation::{NSArray, NSDictionary, NSNumber, NSString};
use objc2_web_kit::{
    WKContentWorld, WKFrameInfo, WKScriptMessage, WKUserScript, WKUserScriptInjectionTime,
    WKWebView, WKWebViewConfiguration,
};

use super::PageState;
use super::delegate::PageDelegate;
use crate::web_view::PageEvent;

/// The content world `player.js` runs in, apart from the page's scripts.
const WORLD: &str = "PapoPlayerMedia";
/// The message `player.js` posts: `[kind, frame, value]`.
const MEDIA_HANDLER: &str = "papoPlayer";
/// The message `fullscreen.js` posts.
const FULLSCREEN_HANDLER: &str = "papoPlayerFullscreen";
/// The most frames a page may report, and the longest name one may give itself: a page can't
/// grow Papo's memory by posting.
const MOST_FRAMES: usize = 64;
const LONGEST_FRAME_NAME: usize = 64;

/// A page's frames and its sound.
pub(super) struct Media {
    muted: bool,
    /// Whether the shell was last told the page sounds.
    sounding: bool,
    /// Each reporting frame, by the name it gave itself.
    frames: HashMap<String, Retained<WKFrameInfo>>,
    /// The frames whose audio or video sounds.
    sounding_frames: HashSet<String>,
}

impl Media {
    pub(super) fn new(muted: bool) -> Media {
        Media {
            muted,
            sounding: false,
            frames: HashMap::new(),
            sounding_frames: HashSet::new(),
        }
    }

    /// Whether the page sounds now, when that changed since the shell was told.
    fn sound_change(&mut self) -> Option<bool> {
        let sounding = !self.muted && !self.sounding_frames.is_empty();
        (sounding != self.sounding).then(|| {
            self.sounding = sounding;
            sounding
        })
    }
}

/// Adds the scripts and their message handlers (`delegate`) to a page's `configuration`, the
/// page starting `muted` or not.
pub(super) fn install(
    configuration: &WKWebViewConfiguration,
    delegate: &PageDelegate,
    muted: bool,
    mtm: MainThreadMarker,
) {
    let media_source = format!(
        "((initialMute) => {{\n{}\n}})({muted});",
        include_str!("player.js")
    );
    let world = world(mtm);
    let handler = ProtocolObject::from_ref(delegate);
    // SAFETY: a configuration made for this page, before its view, on the main thread; the
    // controller keeps the handler while it is installed.
    unsafe {
        let media = WKUserScript::initWithSource_injectionTime_forMainFrameOnly_inContentWorld(
            WKUserScript::alloc(mtm),
            &NSString::from_str(&media_source),
            WKUserScriptInjectionTime::AtDocumentStart,
            false,
            &world,
        );
        let fullscreen = WKUserScript::initWithSource_injectionTime_forMainFrameOnly(
            WKUserScript::alloc(mtm),
            &NSString::from_str(include_str!("fullscreen.js")),
            WKUserScriptInjectionTime::AtDocumentStart,
            false,
        );
        let controller = configuration.userContentController();
        controller.addUserScript(&media);
        controller.addUserScript(&fullscreen);
        controller.addScriptMessageHandler_contentWorld_name(
            handler,
            &world,
            &NSString::from_str(MEDIA_HANDLER),
        );
        controller.addScriptMessageHandler_name(handler, &NSString::from_str(FULLSCREEN_HANDLER));
    }
}

/// Takes the message handlers out of a closing page's `configuration` (the controller holds
/// them, and through them the page's state).
pub(super) fn uninstall(configuration: &WKWebViewConfiguration, mtm: MainThreadMarker) {
    // SAFETY: the page's own controller, on the main thread.
    unsafe {
        let controller = configuration.userContentController();
        controller.removeScriptMessageHandlerForName_contentWorld(
            &NSString::from_str(MEDIA_HANDLER),
            &world(mtm),
        );
        controller.removeScriptMessageHandlerForName(&NSString::from_str(FULLSCREEN_HANDLER));
    }
}

/// A message from a frame's script.
pub(super) fn received(state: &PageState, message: &WKScriptMessage, mtm: MainThreadMarker) {
    if state.closed.get() {
        return;
    }
    // SAFETY: the message WebKit lent for this call, on the main thread.
    let (name, body, frame, web_view) = unsafe {
        (
            message.name().to_string(),
            message.body(),
            message.frameInfo(),
            message.webView(),
        )
    };
    if name == FULLSCREEN_HANDLER {
        if state.take_gesture() {
            state.tell(PageEvent::FullScreen);
        }
        return;
    }
    if name != MEDIA_HANDLER {
        return;
    }
    let Some((kind, frame_name, value)) = parts(&body) else {
        return;
    };
    let change = {
        let mut media = state.media.borrow_mut();
        match kind.as_str() {
            "frame" if media.frames.len() < MOST_FRAMES => {
                media.frames.insert(frame_name, frame.clone());
                if let Some(web_view) = &web_view {
                    set_muted(web_view, &frame, media.muted, mtm);
                }
                None
            }
            "unload" => {
                media.frames.remove(&frame_name);
                media.sounding_frames.remove(&frame_name);
                media.sound_change()
            }
            "sound" if media.frames.contains_key(&frame_name) => {
                if value
                    .as_deref()
                    .and_then(|value| value.downcast_ref::<NSNumber>())
                    .is_some_and(NSNumber::boolValue)
                {
                    media.sounding_frames.insert(frame_name);
                } else {
                    media.sounding_frames.remove(&frame_name);
                }
                media.sound_change()
            }
            _ => None,
        }
    };
    if let Some(sounding) = change {
        state.tell(PageEvent::Sound(sounding));
    }
}

/// Mutes or unmutes every frame of `web_view`.
pub(super) fn mute(web_view: &WKWebView, state: &PageState, muted: bool, mtm: MainThreadMarker) {
    let change = {
        let mut media = state.media.borrow_mut();
        if media.muted == muted {
            return;
        }
        media.muted = muted;
        for frame in media.frames.values() {
            set_muted(web_view, frame, muted, mtm);
        }
        media.sound_change()
    };
    if let Some(sounding) = change {
        state.tell(PageEvent::Sound(sounding));
    }
}

/// Asks `frame`'s `player.js` to mute or unmute.
fn set_muted(web_view: &WKWebView, frame: &WKFrameInfo, muted: bool, mtm: MainThreadMarker) {
    let key = NSString::from_str("muted");
    let value = NSNumber::new_bool(muted);
    let arguments = NSDictionary::<NSString, AnyObject>::from_slices(&[&*key], &[value.as_ref()]);
    // SAFETY: a live view and one of its frames, on the main thread; the script only calls the
    // function `player.js` defined in Papo's world.
    unsafe {
        web_view.callAsyncJavaScript_arguments_inFrame_inContentWorld_completionHandler(
            &NSString::from_str("globalThis.papoSetPlayerMuted?.(muted)"),
            Some(&arguments),
            Some(frame),
            &world(mtm),
            None,
        );
    }
}

/// A `player.js` message's kind, frame name and value, when it is one.
fn parts(body: &AnyObject) -> Option<(String, String, Option<Retained<AnyObject>>)> {
    let parts = body.downcast_ref::<NSArray>()?;
    if parts.count() != 3 {
        return None;
    }
    let kind = parts
        .objectAtIndex(0)
        .downcast::<NSString>()
        .ok()?
        .to_string();
    let frame = parts
        .objectAtIndex(1)
        .downcast::<NSString>()
        .ok()?
        .to_string();
    if frame.len() > LONGEST_FRAME_NAME {
        return None;
    }
    Some((kind, frame, Some(parts.objectAtIndex(2))))
}

/// Papo's content world.
fn world(mtm: MainThreadMarker) -> Retained<WKContentWorld> {
    // SAFETY: a named world WebKit makes once and gives back after, on the main thread.
    unsafe { WKContentWorld::worldWithName(&NSString::from_str(WORLD), mtm) }
}
