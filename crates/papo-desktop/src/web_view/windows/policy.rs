//! WebView2 callbacks. Install restrictions before the first document is requested.

use std::rc::Rc;

use webview2_com::Microsoft::Web::WebView2::Win32::{
    COREWEBVIEW2_PERMISSION_STATE_DENY, ICoreWebView2, ICoreWebView2_4, ICoreWebView2_8,
    ICoreWebView2NavigationCompletedEventArgs2, ICoreWebView2NavigationStartingEventHandler,
};
use webview2_com::{
    ContainsFullScreenElementChangedEventHandler, DownloadStartingEventHandler,
    IsDocumentPlayingAudioChangedEventHandler, NavigationCompletedEventHandler,
    NavigationStartingEventHandler, NewWindowRequestedEventHandler,
    PermissionRequestedEventHandler, ProcessFailedEventHandler, take_pwstr,
};
use windows::core::{BOOL, Interface, PWSTR, Result};

use super::super::navigation::{self, Decision, Navigation, Response, Target};
use super::{Page, PageEvent};

pub(super) fn install(page: &Rc<Page>, web: &ICoreWebView2) -> Result<()> {
    // SAFETY: callbacks stay on the UI apartment. Each captures only a weak
    // page and the controller closes before its slot or apartment is released.
    unsafe {
        let settings = web.Settings()?;
        settings.SetAreDefaultContextMenusEnabled(false)?;
        settings.SetAreDefaultScriptDialogsEnabled(false)?;
        settings.SetAreDevToolsEnabled(false)?;
        settings.SetIsWebMessageEnabled(false)?;
        settings.SetAreHostObjectsAllowed(false)?;
        settings.SetIsBuiltInErrorPageEnabled(false)?;
        let mut token = 0;
        identify_embed(page, web)?;
        web.add_NavigationStarting(&starting(page, Target::MainFrame), &raw mut token)?;
        web.add_FrameNavigationStarting(&starting(page, Target::Subframe), &raw mut token)?;
        web.add_PermissionRequested(
            &PermissionRequestedEventHandler::create(Box::new(|_, args| {
                if let Some(args) = args {
                    args.SetState(COREWEBVIEW2_PERMISSION_STATE_DENY)?;
                }
                Ok(())
            })),
            &raw mut token,
        )?;
        web.cast::<ICoreWebView2_4>()?.add_DownloadStarting(
            &DownloadStartingEventHandler::create(Box::new(|_, args| {
                if let Some(args) = args {
                    args.SetCancel(true)?;
                    args.SetHandled(true)?;
                }
                Ok(())
            })),
            &raw mut token,
        )?;
        let weak = Rc::downgrade(page);
        web.add_NewWindowRequested(
            &NewWindowRequestedEventHandler::create(Box::new(move |_, args| {
                if let Some(args) = args {
                    args.SetHandled(true)?;
                    if let Some(p) = weak.upgrade() {
                        let mut gesture = BOOL::default();
                        args.IsUserInitiated(&raw mut gesture)?;
                        let mut uri = PWSTR::null();
                        args.Uri(&raw mut uri)?;
                        allowed(&p, Target::NewWindow, &take_pwstr(uri), gesture.as_bool());
                    }
                }
                Ok(())
            })),
            &raw mut token,
        )?;
        let weak = Rc::downgrade(page);
        web.add_ProcessFailed(
            &ProcessFailedEventHandler::create(Box::new(move |_, _| {
                if let Some(p) = weak.upgrade() {
                    p.tell(PageEvent::Failed);
                }
                Ok(())
            })),
            &raw mut token,
        )?;
        let weak = Rc::downgrade(page);
        web.add_NavigationCompleted(
            &NavigationCompletedEventHandler::create(Box::new(move |sender, args| {
                if let (Some(p), Some(web), Some(args)) = (weak.upgrade(), sender, args) {
                    let mut ok = BOOL::default();
                    args.IsSuccess(&raw mut ok)?;
                    let mut code = 0;
                    args.cast::<ICoreWebView2NavigationCompletedEventArgs2>()?
                        .HttpStatusCode(&raw mut code)?;
                    let mut uri = PWSTR::null();
                    web.Source(&raw mut uri)?;
                    let response = Response {
                        main_frame: true,
                        address: &take_pwstr(uri),
                        can_show: ok.as_bool(),
                        attachment: false,
                        status: u16::try_from(code).ok(),
                        painted: p.painted.get(),
                    };
                    match navigation::decide_response(&response, |url| (p.spec.keeps)(url)) {
                        Decision::Allow => {
                            if !p.painted.replace(true) {
                                p.tell(PageEvent::Painted);
                            }
                        }
                        Decision::Fail => p.tell(PageEvent::Failed),
                        Decision::Browser(_) | Decision::Refuse => {}
                    }
                }
                Ok(())
            })),
            &raw mut token,
        )?;
        media(page, web)
    }
}

fn identify_embed(page: &Rc<Page>, web: &ICoreWebView2) -> Result<()> {
    // SAFETY: page and controller belong to this apartment. The callback holds
    // a weak reference and uses the request only during the event.
    unsafe {
        let mut token = 0;
        // Chromium can discard the referrer from the navigation request.
        // Apply Papo's app identity to the provider document at dispatch.
        web.AddWebResourceRequestedFilter(
            &windows::core::HSTRING::from(&page.spec.address),
            webview2_com::Microsoft::Web::WebView2::Win32::COREWEBVIEW2_WEB_RESOURCE_CONTEXT_DOCUMENT,
        )?;
        let weak = Rc::downgrade(page);
        web.add_WebResourceRequested(
            &webview2_com::WebResourceRequestedEventHandler::create(Box::new(move |_, args| {
                if let (Some(p), Some(args)) = (weak.upgrade(), args) {
                    let request = args.Request()?;
                    let mut uri = PWSTR::null();
                    request.Uri(&raw mut uri)?;
                    if take_pwstr(uri) == p.spec.address {
                        request.Headers()?.SetHeader(
                            windows::core::w!("Referer"),
                            &windows::core::HSTRING::from(
                                super::REFERER.to_string_lossy().as_ref(),
                            ),
                        )?;
                    }
                }
                Ok(())
            })),
            &raw mut token,
        )
    }
}

fn starting(page: &Rc<Page>, target: Target) -> ICoreWebView2NavigationStartingEventHandler {
    let weak = Rc::downgrade(page);
    NavigationStartingEventHandler::create(Box::new(move |_, args| {
        if let Some(args) = args {
            // SAFETY: args is valid during this synchronous callback. Refuse
            // by default, including when a property cannot be read.
            unsafe {
                args.SetCancel(true)?;
                if let Some(p) = weak.upgrade() {
                    let mut gesture = BOOL::default();
                    args.IsUserInitiated(&raw mut gesture)?;
                    let mut uri = PWSTR::null();
                    args.Uri(&raw mut uri)?;
                    if allowed(&p, target, &take_pwstr(uri), gesture.as_bool()) {
                        args.SetCancel(false)?;
                    }
                }
            }
        }
        Ok(())
    }))
}

fn allowed(p: &Page, target: Target, address: &str, gesture: bool) -> bool {
    let request = Navigation {
        target,
        address,
        gesture,
        download: false,
        painted: p.painted.get(),
    };
    match navigation::decide(&request, |url| (p.spec.keeps)(url)) {
        Decision::Allow => return true,
        Decision::Fail => p.tell(PageEvent::Failed),
        Decision::Browser(url) => p.tell(PageEvent::OpenInBrowser(url)),
        Decision::Refuse => {}
    }
    false
}

fn media(page: &Rc<Page>, web: &ICoreWebView2) -> Result<()> {
    // SAFETY: handlers use the sender only for the duration of the callback.
    unsafe {
        let mut token = 0;
        let weak = Rc::downgrade(page);
        web.add_ContainsFullScreenElementChanged(
            &ContainsFullScreenElementChangedEventHandler::create(Box::new(move |sender, _| {
                if let (Some(p), Some(web)) = (weak.upgrade(), sender) {
                    let mut full = BOOL::default();
                    web.ContainsFullScreenElement(&raw mut full)?;
                    if full.as_bool() {
                        p.tell(PageEvent::FullScreen);
                    }
                }
                Ok(())
            })),
            &raw mut token,
        )?;
        let weak = Rc::downgrade(page);
        web.cast::<ICoreWebView2_8>()?
            .add_IsDocumentPlayingAudioChanged(
                &IsDocumentPlayingAudioChangedEventHandler::create(Box::new(move |sender, _| {
                    if let (Some(p), Some(web)) = (weak.upgrade(), sender) {
                        let mut audible = BOOL::default();
                        web.cast::<ICoreWebView2_8>()?
                            .IsDocumentPlayingAudio(&raw mut audible)?;
                        p.tell(PageEvent::Sound(audible.as_bool()));
                    }
                    Ok(())
                })),
                &raw mut token,
            )
    }
}

/// Keep Escape and the application's Ctrl shortcuts with Papo while the
/// renderer child has native focus. Post, since WebView2 blocks its browser
/// process for the duration of this callback.
pub(super) fn keyboard(page: &Rc<Page>, controller: &super::ICoreWebView2Controller) -> Result<()> {
    use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetKeyState, SetFocus, VK_CONTROL, VK_ESCAPE,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GA_ROOT, GetAncestor, PostMessageW, WM_KEYDOWN, WM_KEYUP,
    };

    let weak = Rc::downgrade(page);
    let mut token = 0;
    // SAFETY: these HWNDs belong to this controller and its Rune parent on
    // the UI thread. Closing the controller releases the callback.
    unsafe {
        let mut child = HWND::default();
        controller.ParentWindow(&raw mut child)?;
        let root = GetAncestor(child, GA_ROOT);
        controller.add_AcceleratorKeyPressed(
            &webview2_com::AcceleratorKeyPressedEventHandler::create(Box::new(move |_, args| {
                let (Some(p), Some(args)) = (weak.upgrade(), args) else {
                    return Ok(());
                };
                let mut key = 0;
                let mut bits = 0;
                args.VirtualKey(&raw mut key)?;
                args.KeyEventLParam(&raw mut bits)?;
                let down = bits >= 0;
                if key == u32::from(VK_ESCAPE.0) {
                    args.SetHandled(true)?;
                    if down {
                        let _ = SetFocus(Some(root));
                        p.tell(PageEvent::Escape);
                    }
                } else if GetKeyState(i32::from(VK_CONTROL.0)) < 0 {
                    args.SetHandled(true)?;
                    let message = if down { WM_KEYDOWN } else { WM_KEYUP };
                    PostMessageW(
                        Some(root),
                        message,
                        WPARAM(key as usize),
                        LPARAM(bits as isize),
                    )?;
                } else if down {
                    p.tell(PageEvent::Used);
                }
                Ok(())
            })),
            &raw mut token,
        )
    }
}
