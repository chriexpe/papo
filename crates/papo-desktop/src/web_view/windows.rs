//! WebView2 controllers live on Rune's UI thread. Each provider gets a
//! separate user data directory. Late completions only hold weak pages.

#![expect(unsafe_code, reason = "WebView2 COM methods and apartment lifetime")]

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::Arc;

use rune::raw_window_handle::{HasWindowHandle, RawWindowHandle};
use webview2_com::Microsoft::Web::WebView2::Win32::{
    CreateCoreWebView2EnvironmentWithOptions, GetAvailableCoreWebView2BrowserVersionString,
    ICoreWebView2_2, ICoreWebView2_8, ICoreWebView2Controller, ICoreWebView2Environment,
    ICoreWebView2Environment2,
};
use webview2_com::{
    CreateCoreWebView2ControllerCompletedHandler, CreateCoreWebView2EnvironmentCompletedHandler,
    take_pwstr,
};
use windows::Win32::Foundation::{HWND, RECT};
use windows::Win32::System::Com::{COINIT_APARTMENTTHREADED, CoInitializeEx, CoUninitialize};
use windows::core::{HSTRING, Interface, PCWSTR, PWSTR, Result};

use super::{Events, PageEvent, PageId, PageSpec, REFERER, WebEvent};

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
    screen_rect: Cell<Option<RECT>>,
    muted: Cell<bool>,
    painted: Cell<bool>,
    pending: Cell<Option<std::time::Instant>>,
    controller: RefCell<Option<ICoreWebView2Controller>>,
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
            screen_rect: Cell::new(None),
            muted: Cell::new(spec.muted),
            painted: Cell::new(false),
            pending: Cell::new(Some(std::time::Instant::now())),
            controller: RefCell::default(),
        });
        self.open.borrow_mut().insert(id, page);
    }

    pub(super) fn sync_positions(&self) {
        for page in self.open.borrow().values() {
            if let Some(controller) = page.controller.borrow().as_ref()
                && page.sync_window(controller).is_err()
            {
                page.tell(PageEvent::Failed);
            }
        }
    }

    pub(super) fn mount_pending(&self, tx: &mut rune::Tx) {
        for page in self.open.borrow().values() {
            let Some(start) = page.pending.take() else {
                continue;
            };
            if !page.spec.target.in_window() {
                if start.elapsed() < std::time::Duration::from_secs(2) {
                    page.pending.set(Some(start));
                    tx.wake_after(std::time::Duration::from_millis(50));
                } else {
                    page.tell(PageEvent::Failed);
                }
                continue;
            }
            let Some(dir) = self.site(&page.spec.site) else {
                page.tell(PageEvent::Failed);
                continue;
            };
            if !(page.spec.keeps)(&page.spec.address)
                || page.start(&HSTRING::from(dir.as_os_str())).is_err()
            {
                page.tell(PageEvent::Failed);
            }
        }
    }

    pub(super) fn mute(&self, id: PageId, muted: bool) {
        if let Some(page) = self.open.borrow().get(&id) {
            page.muted.set(muted);
            if let Some(c) = page.controller.borrow().as_ref() {
                // SAFETY: all interfaces are obtained from this live STA controller.
                unsafe {
                    if c.CoreWebView2()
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

    fn start(self: &Rc<Self>, folder: &HSTRING) -> Result<()> {
        let page = Rc::downgrade(self);
        let ready =
            CreateCoreWebView2EnvironmentCompletedHandler::create(Box::new(move |status, env| {
                let Some(page) = page.upgrade() else {
                    return Ok(());
                };
                if status.is_err() || env.is_none_or(|env| page.create(&env).is_err()) {
                    page.tell(PageEvent::Failed);
                }
                Ok(())
            }));
        // SAFETY: WebView2 copies the path and retains its completion on this STA.
        unsafe { CreateCoreWebView2EnvironmentWithOptions(PCWSTR::null(), folder, None, &ready) }
    }

    fn create(self: &Rc<Self>, env: &ICoreWebView2Environment) -> Result<()> {
        let Some(RawWindowHandle::Win32(handle)) =
            self.spec.target.window_handle().ok().map(|h| h.as_raw())
        else {
            self.tell(PageEvent::Failed);
            return Ok(());
        };
        let page = Rc::downgrade(self);
        let environment = env.clone();
        let ready = CreateCoreWebView2ControllerCompletedHandler::create(Box::new(
            move |status, controller| {
                if let Some(c) = controller {
                    if let Some(page) = page.upgrade() {
                        if status.is_ok() && page.configure(&environment, &c).is_ok() {
                            *page.controller.borrow_mut() = Some(c);
                            return Ok(());
                        }
                        page.tell(PageEvent::Failed);
                    }
                    // SAFETY: release a late or partially configured controller on its STA.
                    unsafe {
                        let _ = c.Close();
                    }
                } else if let Some(page) = page.upgrade() {
                    page.tell(PageEvent::Failed);
                }
                Ok(())
            },
        ));
        // SAFETY: the NativeView owns this child container and WebView2 retains the callback.
        unsafe { env.CreateCoreWebView2Controller(HWND(handle.hwnd.get() as _), &ready) }
    }

    /// The slot's child HWND is the authority for physical pixels. Its parent
    /// clips the visible part while the browser retains the full layout size.
    fn sync_window(&self, controller: &ICoreWebView2Controller) -> Result<()> {
        use windows::Win32::UI::WindowsAndMessaging::{GetClientRect, GetWindowRect};
        // SAFETY: the page owns both its controller and the native slot on this STA.
        unsafe {
            let mut child = HWND::default();
            controller.ParentWindow(&raw mut child)?;
            let mut screen = RECT::default();
            GetWindowRect(child, &raw mut screen)?;
            if self.screen_rect.get() != Some(screen) {
                // A scroll or title-bar drag translates the entire HWND tree.
                // Reapplying the size there queues unnecessary browser layouts.
                if self.screen_rect.get().is_none_or(|old| {
                    old.right - old.left != screen.right - screen.left
                        || old.bottom - old.top != screen.bottom - screen.top
                }) {
                    let mut client = RECT::default();
                    GetClientRect(child, &raw mut client)?;
                    controller.SetBounds(client)?;
                }
                controller.NotifyParentWindowPositionChanged()?;
                self.screen_rect.set(Some(screen));
            }
        }
        Ok(())
    }

    fn configure(
        self: &Rc<Self>,
        env: &ICoreWebView2Environment,
        c: &ICoreWebView2Controller,
    ) -> Result<()> {
        // SAFETY: the controller and its environment belong to the current STA.
        unsafe {
            self.sync_window(c)?;
            let weak = Rc::downgrade(self);
            let mut token = 0;
            c.add_GotFocus(
                &webview2_com::FocusChangedEventHandler::create(Box::new(move |_, _| {
                    if let Some(p) = weak.upgrade() {
                        p.tell(PageEvent::Used);
                    }
                    Ok(())
                })),
                &raw mut token,
            )?;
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
            web.cast::<ICoreWebView2_2>()?
                .NavigateWithWebResourceRequest(&request)?;
            c.SetIsVisible(true)
        }
    }
}

impl Drop for Page {
    fn drop(&mut self) {
        if let Some(c) = self.controller.get_mut().take() {
            // SAFETY: close once, before releasing the native slot.
            unsafe {
                let _ = c.Close();
            }
        }
    }
}
