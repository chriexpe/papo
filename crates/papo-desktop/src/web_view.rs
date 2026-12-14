//! Provider pages in a WebView (`docs/design.md` §15.3–§15.5; `docs/papo-desktop.md` §5): on
//! Linux, WPE WebKit found when the app runs, rendering each page into dmabufs that Rune draws
//! in the page's box, so a player scrolls and clips with its row, under the glass pills, with
//! menus, dialogs and the viewer drawn above it. Everything WPE does runs on one thread of its
//! own with its own GLib main loop, so nothing here polls the window's frames. On macOS, a
//! `WKWebView` hosted beneath Rune's canvas in the page's box (`webkit`), on the main thread.
//!
//! Owns the WebView side: opening, sizing, input, sound and closing pages, and each site's
//! stored data. Which players are live, consent, budgets and drawing are the player's
//! (`provider_players`); which address may load is the SDK's (`ProviderPlayer`).
//!
//! Without WPE WebKit (not installed, too old, or no GPU that imports dmabufs) the thread
//! reports [`WebEvent::Unavailable`] and the players stay off (§15.7); nothing else changes.
//! Windows hosts WebView2 in the same under-canvas slots as macOS.

use std::path::PathBuf;
use std::sync::Arc;

use rune::El;

#[cfg(target_os = "linux")]
mod classes;
#[cfg(target_os = "linux")]
mod document_filter;
#[cfg(target_os = "linux")]
mod frames;
#[cfg(target_os = "linux")]
mod glib;
pub(crate) mod keys;
#[cfg(target_os = "linux")]
mod library;
#[cfg(any(target_os = "macos", windows, test))]
mod navigation;
#[cfg(target_os = "linux")]
mod page;
#[cfg(target_os = "linux")]
mod policy;
#[cfg(target_os = "linux")]
mod runtime;
pub(crate) mod site_storage;
#[cfg(target_os = "linux")]
mod sites;
#[cfg(target_os = "macos")]
#[cfg_attr(
    test,
    expect(dead_code, reason = "unit tests use a recorder, not WebKit")
)]
mod webkit;
#[cfg(windows)]
#[cfg_attr(test, expect(dead_code, reason = "unit tests use a recorder"))]
#[path = "web_view/windows.rs"]
mod webkit;

use keys::KeyPress;

/// Gives the process its app ID as GLib's program name. Without a `GApplication`, WebKit takes
/// its application ID from that name, else makes up `org.webkit.app-<hash>`. Inside Flatpak it
/// names each web process's accessibility bus name after it, the Flatpak portal refuses a name
/// outside the app's ID, and WebKit then aborts the whole app as the page opens. GLib takes the
/// name once: call before any thread starts.
#[cfg(target_os = "linux")]
pub(crate) fn name_program(app_id: &str) {
    glib::set_program_name(app_id);
}

/// Where a page's pixels go. On Linux, the frames WPE renders, drawn in the page's box as a
/// `NativeSurface`: Rune draws them, so they scroll, clip and sit under the glass like any
/// picture. On macOS, the container of the page's own `WKWebView`, hosted beneath Rune's canvas
/// (`El::native_view_under`): Rune leaves the page's box transparent and draws everything that
/// is above it over the view.
#[cfg(not(any(target_os = "macos", windows)))]
pub(crate) type PageTarget = rune::NativeSurface;
#[cfg(any(target_os = "macos", windows))]
pub(crate) type PageTarget = rune::NativeView;

/// A target for a page opened now; on Linux, frames landing on it wake the window with `waker`.
pub(crate) fn new_target(waker: Option<&rune::Waker>) -> PageTarget {
    #[cfg(not(any(target_os = "macos", windows)))]
    {
        let target = rune::NativeSurface::new();
        if let Some(waker) = waker {
            target.set_waker(Arc::clone(waker));
        }
        target
    }
    #[cfg(any(target_os = "macos", windows))]
    {
        // The view draws itself; nothing has to wake the window.
        let _ = waker;
        rune::NativeView::new()
    }
}

/// `page` showing `target` across its box (its row's or the viewer's).
pub(crate) fn show(page: El, target: &PageTarget) -> El {
    #[cfg(not(any(target_os = "macos", windows)))]
    {
        page.native_surface(target, rune::SurfaceFit::Fill)
    }
    #[cfg(any(target_os = "macos", windows))]
    {
        page.native_view_under(target)
    }
}

/// The page that embeds a player, as players ask (`YouTube` refuses to play without one):
/// Papo's own identity, never a real site. Sent with the player's document.
#[cfg(any(target_os = "linux", target_os = "macos", windows))]
#[cfg_attr(
    all(test, any(target_os = "macos", windows)),
    expect(dead_code, reason = "unit tests use a recorder, not WebKit")
)]
const REFERER: &std::ffi::CStr = c"https://io.github.chriexpe.papo/";

/// A page, numbered by its opener.
pub(crate) type PageId = u64;

/// Where the WebView thread sends what happens; it runs on that thread, so it only posts.
pub(crate) type Events = Arc<dyn Fn(WebEvent) + Send + Sync>;

/// What happens in the WebViews.
#[derive(Clone, Debug, PartialEq, Eq)]
#[cfg_attr(
    not(target_os = "linux"),
    expect(
        dead_code,
        reason = "the storage sweep is WPE's; macOS unit tests use a recorder, not WebKit"
    )
)]
pub(crate) enum WebEvent {
    /// Pages can be opened.
    Ready,
    /// They can't, and why (for the log).
    Unavailable(String),
    /// Something happened in page `0`.
    Page(PageId, PageEvent),
    /// Current profile-wide provider storage after an idle-cache sweep.
    Storage(site_storage::Usage),
    /// Whether `site` has cookies or other data stored.
    SiteData { site: String, has_data: bool },
}

/// What happens in a page.
#[derive(Clone, Debug, PartialEq, Eq)]
#[cfg_attr(
    any(target_os = "macos", all(windows, test)),
    expect(
        dead_code,
        reason = "the page's cursor is WPE's (AppKit shows WebKit's); macOS unit tests use a recorder"
    )
)]
pub(crate) enum PageEvent {
    /// Its first frame is drawn: the player is up.
    Painted,
    /// It couldn't load, or its process ended.
    Failed,
    /// It started or stopped making sound.
    Sound(bool),
    /// The provider asked for full screen: Papo's viewer takes the player.
    FullScreen,
    /// The person clicked something that leaves the player: open it in the browser.
    OpenInBrowser(String),
    /// The cursor the page wants over it, by CSS name.
    Cursor(String),
    /// The person pressed or typed in the page (macOS, where the page hears `AppKit`'s input
    /// itself; on Linux the shell sees the input it forwards).
    #[cfg_attr(
        target_os = "linux",
        expect(
            dead_code,
            reason = "WKWebView hears its own input; WPE's is forwarded"
        )
    )]
    Used,
    /// WebView2 returned the keyboard to the host.
    #[cfg(windows)]
    Escape,
}

/// What a page opens with.
#[derive(Clone)]
#[cfg_attr(
    target_os = "macos",
    expect(
        dead_code,
        reason = "WPE renders at the box's size; a WKWebView takes its container's"
    )
)]
pub(crate) struct PageSpec {
    /// The player's address (the SDK's `ProviderPlayer::address`).
    pub(crate) address: String,
    /// Whether an address is still the player; anything else goes to the browser.
    pub(crate) keeps: Arc<dyn Fn(&str) -> bool + Send + Sync>,
    /// The site whose storage the page uses (`PlayerProvider::key`).
    pub(crate) site: String,
    /// The box, in points.
    pub(crate) size_pt: [f32; 2],
    /// Pixels a point.
    pub(crate) scale: f32,
    /// Where its pixels go.
    pub(crate) target: PageTarget,
    /// Whether it starts without sound.
    pub(crate) muted: bool,
}

/// A pointer button the page hears. The secondary button opens Papo's menu instead.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum PointerButton {
    Primary,
}

/// Input for a page, in points from its box's top left.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum PageInput {
    Move {
        x: f32,
        y: f32,
    },
    Leave,
    Down {
        x: f32,
        y: f32,
        button: PointerButton,
    },
    Up {
        x: f32,
        y: f32,
        button: PointerButton,
    },
    /// A wheel or touchpad, in WPE's direction (positive scrolls down and right).
    Wheel {
        x: f32,
        y: f32,
        dx: f32,
        dy: f32,
        precise: bool,
        #[cfg(windows)]
        ticks: Option<f32>,
    },
    Key(KeyPress),
}

/// What the players ask of the WebViews: [`WebViews`] in the app, a recorder in tests.
pub(crate) trait PageHost {
    #[cfg(windows)]
    fn mount_pending(&self, _tx: &mut rune::Tx, _window: Option<&rune::WindowHandle>) {}
    /// Notify already mounted controllers when their parent or a row moves.
    #[cfg(windows)]
    fn sync_positions(&self, _draws: Option<(&[rune::NativeViewDraw], f32)>) {}
    /// Opens page `id` (an id still open is closed first).
    fn open(&self, id: PageId, spec: PageSpec);
    /// Page `id`'s box is now `size_pt` at `scale`.
    fn resize(&self, id: PageId, size_pt: [f32; 2], scale: f32);
    /// Forwards `input` to page `id`.
    fn input(&self, id: PageId, input: PageInput);
    /// Page `id` has the keyboard, or no longer has it.
    fn focus(&self, id: PageId, focused: bool);
    /// Mutes or unmutes page `id`.
    fn mute(&self, id: PageId, muted: bool);
    /// Page `id` is in the viewer, or back in its row: the wheel over it is the page's only in
    /// the viewer. WPE hears the wheel the shell forwards (`player_viewer_wheel`); a
    /// `WKWebView` hears `AppKit`'s own and passes it on while in a row.
    fn in_viewer(&self, id: PageId, in_viewer: bool);
    /// Closes page `id`.
    fn close(&self, id: PageId);
    /// Reports whether `site` has data stored ([`WebEvent::SiteData`]).
    fn report_site(&self, site: String);
    /// Removes everything `site` stored, then reports it.
    fn clear_site(&self, site: String);
}

/// The WebView thread and the pages on it.
#[cfg_attr(
    all(test, not(target_os = "linux")),
    expect(dead_code, reason = "unit tests use a recorder, not WebKit")
)]
pub(crate) struct WebViews {
    #[cfg(target_os = "linux")]
    thread: runtime::Thread,
    /// macOS: the pages, when WebKit could start (on the main thread).
    #[cfg(any(target_os = "macos", windows))]
    pages: Option<webkit::Pages>,
}

#[cfg_attr(
    not(any(target_os = "linux", target_os = "macos", windows)),
    expect(
        clippy::needless_pass_by_value,
        reason = "no WebView on this platform yet"
    )
)]
#[cfg_attr(
    all(test, not(target_os = "linux")),
    expect(dead_code, reason = "unit tests use a recorder, not WebKit")
)]
impl WebViews {
    /// Starts the WebView thread: it opens WPE WebKit and its display on the GPU at
    /// `render_node` (the one Rune draws on, R-013), keeping sites' data under `root`, then
    /// reports [`WebEvent::Ready`] or [`WebEvent::Unavailable`] to `events`. On macOS WebKit
    /// runs on the calling (main) thread and reports at once.
    pub(crate) fn start(root: PathBuf, render_node: Option<String>, events: Events) -> WebViews {
        Self::with_storage_target(root, render_node, events, site_storage::TARGET_BYTES)
    }

    fn with_storage_target(
        root: PathBuf,
        render_node: Option<String>,
        events: Events,
        target_bytes: u64,
    ) -> WebViews {
        #[cfg(target_os = "linux")]
        {
            WebViews {
                thread: runtime::Thread::start(root, render_node, events, target_bytes),
            }
        }
        #[cfg(any(target_os = "macos", windows))]
        {
            // No GPU to pick, and WebKit sizes its own caches.
            let _ = (render_node, target_bytes);
            let report = Arc::clone(&events);
            match webkit::Pages::start(root, events) {
                Ok(pages) => {
                    report(WebEvent::Ready);
                    WebViews { pages: Some(pages) }
                }
                Err(reason) => {
                    report(WebEvent::Unavailable(reason));
                    WebViews { pages: None }
                }
            }
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        {
            let _ = (root, render_node, target_bytes);
            events(WebEvent::Unavailable(
                "no WebView on this platform yet".into(),
            ));
            WebViews {}
        }
    }

    #[cfg(target_os = "linux")]
    fn call(&self, id: PageId, call: PageCall) {
        self.thread.run(move |runtime| runtime.call(id, call));
    }

    /// macOS: the pages, when WebKit started.
    #[cfg(any(target_os = "macos", windows))]
    fn pages(&self) -> Option<&webkit::Pages> {
        self.pages.as_ref()
    }
}

// On macOS Rune sizes the page's view with its box, AppKit gives it the pointer and keys, and
// Rune moves the keyboard into it: resize, input and focus have nothing to do there.
impl PageHost for WebViews {
    #[cfg(windows)]
    fn sync_positions(&self, draws: Option<(&[rune::NativeViewDraw], f32)>) {
        if let Some(pages) = self.pages() {
            pages.sync_positions(draws);
        }
    }
    #[cfg(windows)]
    fn mount_pending(&self, tx: &mut rune::Tx, window: Option<&rune::WindowHandle>) {
        if let Some(pages) = self.pages() {
            pages.mount_pending(tx, window);
        }
    }
    fn open(&self, id: PageId, spec: PageSpec) {
        #[cfg(target_os = "linux")]
        self.thread.run(move |runtime| runtime.open(id, spec));
        #[cfg(any(target_os = "macos", windows))]
        if let Some(pages) = self.pages() {
            pages.open(id, &spec);
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        let _ = (id, spec);
    }

    fn resize(&self, id: PageId, size_pt: [f32; 2], scale: f32) {
        #[cfg(target_os = "linux")]
        self.call(id, PageCall::Resize { size_pt, scale });
        #[cfg(not(target_os = "linux"))]
        let _ = (id, size_pt, scale);
    }

    fn input(&self, id: PageId, input: PageInput) {
        #[cfg(target_os = "linux")]
        self.call(id, PageCall::Input(input));
        #[cfg(windows)]
        if let Some(pages) = self.pages() {
            pages.input(id, input);
        }
        #[cfg(not(any(windows, target_os = "linux")))]
        let _ = (id, input);
    }

    fn focus(&self, id: PageId, focused: bool) {
        #[cfg(target_os = "linux")]
        self.call(id, PageCall::Focus(focused));
        #[cfg(windows)]
        if let Some(pages) = self.pages() {
            pages.focus(id, focused);
        }
        #[cfg(not(any(windows, target_os = "linux")))]
        let _ = (id, focused);
    }

    fn mute(&self, id: PageId, muted: bool) {
        #[cfg(target_os = "linux")]
        self.call(id, PageCall::Mute(muted));
        #[cfg(any(target_os = "macos", windows))]
        if let Some(pages) = self.pages() {
            pages.mute(id, muted);
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        let _ = (id, muted);
    }

    fn in_viewer(&self, id: PageId, in_viewer: bool) {
        #[cfg(any(windows, target_os = "macos"))]
        if let Some(pages) = self.pages() {
            pages.in_viewer(id, in_viewer);
        }
        #[cfg(not(any(windows, target_os = "macos")))]
        let _ = (id, in_viewer);
    }

    fn close(&self, id: PageId) {
        #[cfg(target_os = "linux")]
        self.thread.run(move |runtime| runtime.close(id));
        #[cfg(any(target_os = "macos", windows))]
        if let Some(pages) = self.pages() {
            pages.close(id);
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        let _ = id;
    }

    fn report_site(&self, site: String) {
        #[cfg(target_os = "linux")]
        self.thread.run(move |runtime| runtime.report_site(&site));
        #[cfg(any(target_os = "macos", windows))]
        if let Some(pages) = self.pages() {
            pages.report_site(&site);
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        let _ = site;
    }

    fn clear_site(&self, site: String) {
        #[cfg(target_os = "linux")]
        self.thread.run(move |runtime| runtime.clear_site(&site));
        #[cfg(any(target_os = "macos", windows))]
        if let Some(pages) = self.pages() {
            pages.clear_site(&site);
        }
        #[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
        let _ = site;
    }
}

/// A change to an open page (WPE).
#[derive(Clone, Copy, Debug)]
#[cfg(target_os = "linux")]
enum PageCall {
    Resize { size_pt: [f32; 2], scale: f32 },
    Input(PageInput),
    Focus(bool),
    Mute(bool),
}

#[cfg(test)]
#[cfg(target_os = "linux")]
mod tests;

#[cfg(all(test, target_os = "linux"))]
mod storage_native;
