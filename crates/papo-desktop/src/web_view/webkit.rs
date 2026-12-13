//! Provider pages on macOS (`docs/design.md` §15.3–§15.5): each page a `WKWebView` in its
//! player's `NativeView`, which Rune hosts beneath its canvas (`El::native_view_under`). The
//! row's backdrop, the pills, menus and dialogs draw over the page as they draw over WPE's
//! frames on Linux. WebKit runs on the main thread, where the shell runs, so there is no thread
//! of its own here and every call is made there.
//!
//! The page hears `AppKit`'s own pointer, keys and wheel. `view` keeps Papo's rules over that:
//! inline, the wheel scrolls the conversation; a secondary click opens Papo's menu; the first
//! Esc and the ⌘ chords stay Papo's. `delegate` answers WebKit's questions (what may load, what
//! failed, the dialogs it would show), `media` reports sound and the provider's full screen and
//! mutes, and `sites` keeps each provider's data in a store of its own.
//!
//! Owns opening, muting, placing and closing pages. Which players are live is
//! `provider_players`'; which address may load is the SDK's (`ProviderPlayer::keeps`).
//!
//! Not on macOS (Linux has them): the provider storage sweep (WebKit keeps its stores' files to
//! itself) and the page's cursor (`AppKit` shows WebKit's own).

#![expect(unsafe_code, reason = "WebKit and AppKit calls through objc2")]

mod delegate;
mod media;
mod sites;
mod view;

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::Arc;

use objc2::MainThreadMarker;
use objc2::rc::Retained;
use objc2::runtime::ProtocolObject;
use objc2_app_kit::NSView;
use objc2_foundation::{NSMutableURLRequest, NSProcessInfo, NSSize, NSString, NSURL};
use objc2_web_kit::{WKAudiovisualMediaTypes, WKWebViewConfiguration};
use rune::raw_window_handle::{HasWindowHandle, RawWindowHandle};

use super::{Events, PageEvent, PageId, PageSpec, PageTarget, REFERER, WebEvent};

/// How long after the person's last press or key in a page it may still open the browser or the
/// viewer: what they asked for, not what the page decided on its own.
const GESTURE_S: f64 = 1.0;

/// Every page, on the main thread.
pub(super) struct Pages {
    mtm: MainThreadMarker,
    events: Events,
    sites: sites::Sites,
    open: RefCell<HashMap<PageId, Page>>,
}

/// One open page: its view, the delegate WebKit asks, and what both share.
struct Page {
    view: Retained<view::PageView>,
    delegate: Retained<delegate::PageDelegate>,
    state: Rc<PageState>,
}

/// What a page's view, its delegate and `media` share.
pub(super) struct PageState {
    id: PageId,
    events: Events,
    keeps: Arc<dyn Fn(&str) -> bool + Send + Sync>,
    /// The player's document arrived (`PageEvent::Painted` was sent).
    painted: Cell<bool>,
    /// The viewer has the page: the wheel is the page's.
    in_viewer: Cell<bool>,
    /// When the person last pressed or typed in the page, on the system's uptime clock; taken
    /// by the first request it allows.
    gesture_s: Cell<Option<f64>>,
    /// A Control-click is pressed: its release is the secondary button's too (`view`).
    control_click: Cell<bool>,
    media: RefCell<media::Media>,
    /// It failed (`PageEvent::Failed` was sent): once is enough.
    failed: Cell<bool>,
    /// Closed: nothing more is reported.
    closed: Cell<bool>,
}

impl PageState {
    fn new(id: PageId, events: Events, spec: &PageSpec) -> PageState {
        PageState {
            id,
            events,
            keeps: Arc::clone(&spec.keeps),
            painted: Cell::new(false),
            in_viewer: Cell::new(false),
            gesture_s: Cell::new(None),
            control_click: Cell::new(false),
            media: RefCell::new(media::Media::new(spec.muted)),
            failed: Cell::new(false),
            closed: Cell::new(false),
        }
    }

    /// Tells the shell `event`, while the page is open; a failure only once (a refused load
    /// is refused, then reported failed by WebKit too).
    fn tell(&self, event: PageEvent) {
        if self.closed.get() || (event == PageEvent::Failed && self.failed.replace(true)) {
            return;
        }
        (self.events)(WebEvent::Page(self.id, event));
    }

    /// The person pressed or typed in the page at `at_s` (an event's timestamp, uptime).
    fn used(&self, at_s: f64) {
        self.gesture_s.set(Some(at_s));
        self.tell(PageEvent::Used);
    }

    /// Whether the person used the page within the last [`GESTURE_S`].
    fn recent_gesture(&self) -> bool {
        let now_s = NSProcessInfo::processInfo().systemUptime();
        self.gesture_s
            .get()
            .is_some_and(|at_s| (0.0..GESTURE_S).contains(&(now_s - at_s)))
    }

    /// The recent gesture, used up: one press opens one thing.
    fn take_gesture(&self) -> bool {
        let recent = self.recent_gesture();
        if recent {
            self.gesture_s.set(None);
        }
        recent
    }
}

impl Pages {
    /// WebKit for pages, keeping each site's store identifier under `root`; it runs only on the
    /// main thread.
    pub(super) fn start(root: PathBuf, events: Events) -> Result<Pages, String> {
        let mtm = MainThreadMarker::new().ok_or("WebKit runs only on the main thread")?;
        Ok(Pages {
            mtm,
            events,
            sites: sites::Sites::new(root, mtm),
            open: RefCell::new(HashMap::new()),
        })
    }

    /// Opens page `id` in `spec.target` (an id still open is closed first); one that can't
    /// open fails at once.
    pub(super) fn open(&self, id: PageId, spec: &PageSpec) {
        self.close(id);
        match self.make(id, spec) {
            Ok(page) => {
                self.open.borrow_mut().insert(id, page);
            }
            Err(reason) => {
                log::warn!("a provider page did not open: {reason}");
                (self.events)(WebEvent::Page(id, PageEvent::Failed));
            }
        }
    }

    fn make(&self, id: PageId, spec: &PageSpec) -> Result<Page, String> {
        if !(spec.keeps)(&spec.address) {
            return Err("its address is not the player's".into());
        }
        let url = NSURL::URLWithString(&NSString::from_str(&spec.address))
            .ok_or("its address is not a URL")?;
        let container = container(&spec.target)?;
        let store = self.sites.store(&spec.site)?;
        // SAFETY: a configuration made and set here, on the main thread, before any view.
        let configuration = unsafe { WKWebViewConfiguration::new(self.mtm) };
        // SAFETY: setters of that configuration, on the main thread, before any view.
        unsafe {
            configuration.setWebsiteDataStore(&store);
            // The person pressed play: the player starts without another press.
            configuration
                .setMediaTypesRequiringUserActionForPlayback(WKAudiovisualMediaTypes::None);
            let preferences = configuration.preferences();
            preferences.setJavaScriptCanOpenWindowsAutomatically(false);
            // The provider's full screen opens Papo's viewer instead (`media`).
            preferences.setElementFullscreenEnabled(false);
        }
        let state = Rc::new(PageState::new(id, Arc::clone(&self.events), spec));
        let delegate = delegate::PageDelegate::new(self.mtm, Rc::clone(&state));
        media::install(&configuration, &delegate, spec.muted, self.mtm);
        let view = view::PageView::new(
            self.mtm,
            container.bounds(),
            &configuration,
            Rc::clone(&state),
        );
        let request = NSMutableURLRequest::requestWithURL(&url);
        let referer = REFERER.to_str().map_err(|error| error.to_string())?;
        request.setValue_forHTTPHeaderField(
            Some(&NSString::from_str(referer)),
            &NSString::from_str("Referer"),
        );
        // SAFETY: the view and delegate are live on the main thread; WebKit holds the delegate
        // weakly, and `Page` keeps it as long as the view.
        unsafe {
            view.setNavigationDelegate(Some(ProtocolObject::from_ref(&*delegate)));
            view.setUIDelegate(Some(ProtocolObject::from_ref(&*delegate)));
        }
        // The page lays out at its box's size from the start (a track's compact layout, the
        // player's own size), though Rune mounts the box only once the document is in; Rune's
        // container sizes the view with the box from then on.
        let [width, height] = spec.size_pt;
        container.setFrameSize(NSSize::new(f64::from(width), f64::from(height)));
        container.addSubview(&view);
        // SAFETY: a live view, on the main thread.
        unsafe {
            view.loadRequest(&request);
        }
        Ok(Page {
            view,
            delegate,
            state,
        })
    }

    /// Mutes or unmutes page `id`.
    pub(super) fn mute(&self, id: PageId, muted: bool) {
        if let Some(page) = self.open.borrow().get(&id) {
            media::mute(&page.view, &page.state, muted, self.mtm);
        }
    }

    /// Page `id` is in the viewer (the wheel is the page's), or back in its row.
    pub(super) fn in_viewer(&self, id: PageId, in_viewer: bool) {
        if let Some(page) = self.open.borrow().get(&id) {
            page.state.in_viewer.set(in_viewer);
        }
    }

    /// Closes page `id`: it stops, says nothing more, and leaves its box.
    pub(super) fn close(&self, id: PageId) {
        let Some(page) = self.open.borrow_mut().remove(&id) else {
            return;
        };
        page.state.closed.set(true);
        // SAFETY: a live view on the main thread, taken apart once.
        unsafe {
            page.view.setNavigationDelegate(None);
            page.view.setUIDelegate(None);
            media::uninstall(&page.view.configuration(), self.mtm);
            page.view.stopLoading();
        }
        page.view.removeFromSuperview();
        drop(page.delegate);
    }

    /// Reports whether `site` has data stored ([`WebEvent::SiteData`]).
    pub(super) fn report_site(&self, site: &str) {
        self.sites.report(site, Arc::clone(&self.events));
    }

    /// Removes everything `site` stored, then reports it.
    pub(super) fn clear_site(&self, site: &str) {
        self.sites.clear(site, Arc::clone(&self.events));
    }
}

/// The `NSView` Rune made for `target`, which the page's view goes in.
fn container(target: &PageTarget) -> Result<Retained<NSView>, String> {
    let handle = target
        .window_handle()
        .map_err(|error| format!("no view to host the page: {error}"))?;
    let RawWindowHandle::AppKit(appkit) = handle.as_raw() else {
        return Err("the page's target is not an AppKit view".into());
    };
    let view = appkit.ns_view.as_ptr().cast::<NSView>();
    // SAFETY: Rune's slot owns this live container `NSView` on the main thread; retaining it
    // keeps it alive while the page goes in.
    unsafe { Retained::retain(view) }.ok_or_else(|| "the page's target has no view".into())
}
