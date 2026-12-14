//! WebView2 controllers live on Rune's UI thread. Each provider gets a
//! separate user data directory. Late completions only hold weak pages.

#![expect(unsafe_code, reason = "WebView2 COM methods and apartment lifetime")]

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::Arc;

use rune::raw_window_handle::RawWindowHandle;
use webview2_com::Microsoft::Web::WebView2::Win32::{
    CreateCoreWebView2EnvironmentWithOptions, GetAvailableCoreWebView2BrowserVersionString,
    ICoreWebView2_2, ICoreWebView2_8, ICoreWebView2Controller, ICoreWebView2Environment,
    ICoreWebView2Environment2, ICoreWebView2Environment3,
};
use webview2_com::{
    CreateCoreWebView2CompositionControllerCompletedHandler,
    CreateCoreWebView2EnvironmentCompletedHandler, take_pwstr,
};
use windows::Win32::Foundation::{E_FAIL, HWND};
use windows::Win32::System::Com::{COINIT_APARTMENTTHREADED, CoInitializeEx, CoUninitialize};
use windows::core::{HSTRING, Interface, PCWSTR, PWSTR, Result};

use super::{Events, PageEvent, PageId, PageSpec, REFERER, WebEvent};

#[path = "windows/host.rs"]
mod host;
#[path = "windows/policy.rs"]
mod policy;

pub(super) struct Pages {
    root: PathBuf,
    events: Events,
    open: RefCell<HashMap<PageId, Rc<Page>>>,
    clearing: Arc<std::sync::Mutex<std::collections::HashSet<String>>>,
}

struct Page {
    id: PageId,
    events: Events,
    spec: PageSpec,
    pixels: Cell<[f32; 2]>,
    scale: Cell<f32>,
    inert: Cell<bool>,
    wants_focus: Cell<bool>,
    muted: Cell<bool>,
    painted: Cell<bool>,
    pending: Cell<Option<std::time::Instant>>,
    host: RefCell<Option<host::Host>>,
    in_viewer: Cell<bool>,
}

impl Pages {
    pub(super) fn start(mut root: PathBuf, events: Events) -> std::result::Result<Self, String> {
        // SAFETY: creation, callbacks and destruction all run on the UI thread.
        unsafe {
            let mut version = PWSTR::null();
            GetAvailableCoreWebView2BrowserVersionString(PCWSTR::null(), &raw mut version)
                .map_err(|_| "WebView2 runtime unavailable".to_owned())?;
            drop(take_pwstr(version));
            CoInitializeEx(None, COINIT_APARTMENTTHREADED)
                .ok()
                .map_err(|_| "WebView2 requires a UI apartment".to_owned())?;
        }
        root.push("webview2");
        Ok(Self {
            root,
            events,
            open: RefCell::default(),
            clearing: Arc::default(),
        })
    }

    fn site(&self, key: &str) -> Option<PathBuf> {
        (!key.is_empty()
            && key
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_')))
        .then(|| self.root.join(format!("provider-{key}")))
    }

    pub(super) fn open(&self, id: PageId, spec: &PageSpec) {
        if self
            .clearing
            .lock()
            .is_ok_and(|sites| sites.contains(&spec.site))
        {
            (self.events)(WebEvent::Page(id, PageEvent::Failed));
            return;
        }
        let page = Rc::new(Page {
            id,
            events: Arc::clone(&self.events),
            spec: spec.clone(),
            pixels: Cell::new(spec.size_pt.map(|n| n * spec.scale)),
            scale: Cell::new(spec.scale),
            inert: Cell::new(false),
            wants_focus: Cell::new(false),
            muted: Cell::new(spec.muted),
            painted: Cell::new(false),
            pending: Cell::new(Some(std::time::Instant::now())),
            host: RefCell::default(),
            in_viewer: Cell::new(false),
        });
        self.open.borrow_mut().insert(id, page);
    }

    pub(super) fn sync_positions(&self, draws: Option<(&[rune::NativeViewDraw], f32)>) {
        for page in self.open.borrow().values() {
            if let Some((draws, scale)) = draws {
                let draw = draws
                    .iter()
                    .rev()
                    .find(|d| d.view_id == page.spec.target.id());
                if let Some(d) = draw {
                    page.pixels.set([d.rect[2], d.rect[3]]);
                    page.scale.set(scale);
                }
                let inert = draw.is_none_or(|d| d.inert);
                if page.inert.replace(inert) != inert
                    && let Some(host) = page.host.borrow().as_ref()
                {
                    host.focus(!inert && page.wants_focus.get());
                }
            }
            if let Some(host) = page.host.borrow().as_ref() {
                let result = if draws.is_some() {
                    host.sync(page)
                } else {
                    // SAFETY: a move of this controller's own top-level window.
                    unsafe { host.controller.NotifyParentWindowPositionChanged() }
                };
                if result.is_err() {
                    page.tell(PageEvent::Failed);
                }
            }
        }
    }

    pub(super) fn input(&self, id: PageId, input: super::PageInput) {
        if let Some(page) = self.open.borrow().get(&id)
            && !page.inert.get()
            && let Some(host) = page.host.borrow().as_ref()
        {
            host.input(input, page.scale.get(), page.in_viewer.get());
        }
    }

    pub(super) fn focus(&self, id: PageId, on: bool) {
        if let Some(page) = self.open.borrow().get(&id) {
            page.wants_focus.set(on);
            if let Some(host) = page.host.borrow().as_ref() {
                host.focus(on && !page.inert.get());
            }
        }
    }

    pub(super) fn mount_pending(&self, tx: &mut rune::Tx, window: Option<&rune::WindowHandle>) {
        for page in self.open.borrow().values() {
            let Some(start) = page.pending.take() else {
                continue;
            };
            let Some(window) = window.filter(|_| page.spec.target.dcomp_generation() != 0) else {
                if start.elapsed() < std::time::Duration::from_secs(2) {
                    page.pending.set(Some(start));
                    tx.wake_after(std::time::Duration::from_millis(50));
                } else {
                    page.tell(PageEvent::Failed);
                }
                continue;
            };
            let Some(dir) = self.site(&page.spec.site) else {
                page.tell(PageEvent::Failed);
                continue;
            };
            if !(page.spec.keeps)(&page.spec.address)
                || page
                    .start(&HSTRING::from(dir.as_os_str()), window.clone())
                    .is_err()
            {
                page.tell(PageEvent::Failed);
            }
        }
    }

    pub(super) fn mute(&self, id: PageId, muted: bool) {
        if let Some(page) = self.open.borrow().get(&id) {
            page.muted.set(muted);
            if let Some(host) = page.host.borrow().as_ref() {
                // SAFETY: all interfaces are obtained from this live STA controller.
                unsafe {
                    if host
                        .controller
                        .CoreWebView2()
                        .and_then(|web| web.cast::<ICoreWebView2_8>())
                        .and_then(|web| web.SetIsMuted(muted))
                        .is_err()
                    {
                        page.tell(PageEvent::Failed);
                    }
                }
            }
        }
    }

    pub(super) fn in_viewer(&self, id: PageId, viewer: bool) {
        if let Some(page) = self.open.borrow().get(&id)
            && page.in_viewer.replace(viewer)
            && !viewer
            && let Some(host) = page.host.borrow().as_ref()
        {
            // SAFETY: leave browser fullscreen as well, so the same button can
            // request it again after Papo closes the viewer with Esc or Close.
            unsafe {
                if let Ok(web) = host.controller.CoreWebView2() {
                    let _ = web.ExecuteScript(
                        windows::core::w!(
                            "if(document.fullscreenElement)document.exitFullscreen()"
                        ),
                        None,
                    );
                }
            }
        }
    }

    pub(super) fn close(&self, id: PageId) {
        self.open.borrow_mut().remove(&id);
    }

    pub(super) fn report_site(&self, site: &str) {
        let has_data = self.site(site).is_some_and(|dir| dir.is_dir());
        (self.events)(WebEvent::SiteData {
            site: site.to_owned(),
            has_data,
        });
    }

    pub(super) fn clear_site(&self, site: &str) {
        let Some(dir) = self.site(site) else {
            self.report_site(site);
            return;
        };
        self.open.borrow_mut().retain(|_, p| p.spec.site != site);
        let clearing = Arc::clone(&self.clearing);
        if !clearing
            .lock()
            .is_ok_and(|mut sites| sites.insert(site.to_owned()))
        {
            return;
        }
        let events = Arc::clone(&self.events);
        let site = site.to_owned();
        // The browser can hold files briefly after controller.Close(). Keep
        // the site closed while the worker waits for the profile to unlock.
        std::thread::spawn(move || {
            for _ in 0..20 {
                std::thread::sleep(std::time::Duration::from_millis(150));
                if !dir.is_dir() || std::fs::remove_dir_all(&dir).is_ok() {
                    break;
                }
            }
            let has_data = dir.is_dir();
            if let Ok(mut sites) = clearing.lock() {
                sites.remove(&site);
            }
            events(WebEvent::SiteData { site, has_data });
        });
    }
}

impl Drop for Pages {
    fn drop(&mut self) {
        self.open.get_mut().clear();
        // SAFETY: balances the successful CoInitializeEx in start.
        unsafe {
            CoUninitialize();
        }
    }
}

impl Page {
    fn tell(&self, event: PageEvent) {
        (self.events)(WebEvent::Page(self.id, event));
    }

    fn start(self: &Rc<Self>, folder: &HSTRING, window: rune::WindowHandle) -> Result<()> {
        let page = Rc::downgrade(self);
        let ready =
            CreateCoreWebView2EnvironmentCompletedHandler::create(Box::new(move |status, env| {
                let Some(page) = page.upgrade() else {
                    return Ok(());
                };
                if status.is_err() || env.is_none_or(|env| page.create(&env, &window).is_err()) {
                    page.tell(PageEvent::Failed);
                }
                Ok(())
            }));
        // SAFETY: WebView2 copies the path and retains its completion on this STA.
        unsafe { CreateCoreWebView2EnvironmentWithOptions(PCWSTR::null(), folder, None, &ready) }
    }

    fn create(
        self: &Rc<Self>,
        env: &ICoreWebView2Environment,
        window: &rune::WindowHandle,
    ) -> Result<()> {
        let page = Rc::downgrade(self);
        let environment = env.clone();
        let ready = CreateCoreWebView2CompositionControllerCompletedHandler::create(Box::new(
            move |status, controller| {
                if let Some(view) = controller
                    && let Ok(c) = view.cast::<ICoreWebView2Controller>()
                {
                    if let Some(page) = page.upgrade()
                        && status.is_ok()
                    {
                        // Host owns closing the controller even if attachment fails.
                        if let Ok(host) = host::Host::attach(&page, &c, &view)
                            && page.configure(&environment, &c).is_ok()
                        {
                            host.focus(page.wants_focus.get() && !page.inert.get());
                            *page.host.borrow_mut() = Some(host);
                        } else {
                            page.tell(PageEvent::Failed);
                        }
                        return Ok(());
                    }
                    // SAFETY: release a late controller on its STA.
                    unsafe {
                        let _ = c.Close();
                    }
                }
                if let Some(page) = page.upgrade() {
                    page.tell(PageEvent::Failed);
                }
                Ok(())
            },
        ));
        window
            .with_raw_handle(|handle| {
                let RawWindowHandle::Win32(handle) = handle.as_raw() else {
                    return Err(E_FAIL.into());
                };
                // SAFETY: the controller is parented to Papo's window. Its pixels
                // go exclusively into the Rune-provided visual, never a child HWND.
                unsafe {
                    env.cast::<ICoreWebView2Environment3>()?
                        .CreateCoreWebView2CompositionController(
                            HWND(handle.hwnd.get() as _),
                            &ready,
                        )
                }
            })
            .map_err(|_| E_FAIL)?
    }

    fn configure(
        self: &Rc<Self>,
        env: &ICoreWebView2Environment,
        c: &ICoreWebView2Controller,
    ) -> Result<()> {
        // SAFETY: the controller and its environment belong to the current STA.
        unsafe {
            policy::keyboard(self, c)?;
            let web = c.CoreWebView2()?;
            policy::install(self, &web)?;
            web.cast::<ICoreWebView2_8>()?
                .SetIsMuted(self.muted.get())?;
            let headers = HSTRING::from(format!("Referer: {}\r\n", REFERER.to_string_lossy()));
            let request = env
                .cast::<ICoreWebView2Environment2>()?
                .CreateWebResourceRequest(
                    &HSTRING::from(&self.spec.address),
                    windows::core::w!("GET"),
                    None,
                    &headers,
                )?;
            // Cancel Chromium's chooser as well as document-level file APIs.
            // A navigation can replace the renderer. Install the document
            // script in every frame before letting the first request leave.
            let page = Rc::downgrade(self);
            let browser = web.cast::<ICoreWebView2_2>()?;
            web.AddScriptToExecuteOnDocumentCreated(
                &HSTRING::from(include_str!("windows/files.js")),
                &webview2_com::AddScriptToExecuteOnDocumentCreatedCompletedHandler::create(
                    Box::new(move |result, _| {
                        if let Some(page) = page.upgrade()
                            && (result.is_err()
                                || browser.NavigateWithWebResourceRequest(&request).is_err())
                        {
                            page.tell(PageEvent::Failed);
                        }
                        Ok(())
                    }),
                ),
            )?;
            c.SetIsVisible(true)
        }
    }
}

impl Drop for Page {
    fn drop(&mut self) {
        // Release the visual binding before dropping the slot.
        self.host.get_mut().take();
    }
}

#[cfg(test)]
#[path = "windows/tests.rs"]
mod tests;
