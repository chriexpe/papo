//! WebView2 callbacks. Install restrictions before the first document is requested.

use std::rc::Rc;

use webview2_com::Microsoft::Web::WebView2::Win32::{
    COREWEBVIEW2_PERMISSION_STATE_DENY, ICoreWebView2, ICoreWebView2_4, ICoreWebView2_5,
    ICoreWebView2_8, ICoreWebView2_10, ICoreWebView2_18,
    ICoreWebView2NavigationCompletedEventArgs2, ICoreWebView2NavigationStartingEventHandler,
    ICoreWebView2Settings4,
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
        suppress_prompts(web)?;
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
                    } else if p.in_viewer.get() {
                        p.tell(PageEvent::Escape);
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
        GetKeyState, SetFocus, VK_APPS, VK_CONTROL, VK_ESCAPE, VK_MENU,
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
                } else if key == u32::from(VK_APPS.0)
                    || papo_chord(
                        key,
                        GetKeyState(i32::from(VK_CONTROL.0)) < 0,
                        GetKeyState(i32::from(VK_MENU.0)) < 0,
                    )
                {
                    args.SetHandled(true)?;
                    let message = if down { WM_KEYDOWN } else { WM_KEYUP };
                    PostMessageW(
                        Some(root),
                        message,
                        WPARAM(key as usize),
                        LPARAM(bits as isize),
                    )?;
                } else if down && bits & (1 << 30) == 0 && !(0x10..=0x12).contains(&key) {
                    p.tell(PageEvent::Used);
                }
                Ok(())
            })),
            &raw mut token,
        )
    }
}

// Keep text editing (including Shift variants) and AltGr input in the page.
// The modifier on its own must reach the field before the chord is known.
fn papo_chord(key: u32, ctrl: bool, alt: bool) -> bool {
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        VIRTUAL_KEY, VK_A, VK_BACK, VK_C, VK_CONTROL, VK_DELETE, VK_END, VK_HOME, VK_LEFT,
        VK_RIGHT, VK_SHIFT, VK_V, VK_X, VK_Y, VK_Z,
    };
    ctrl && !alt
        && !matches!(
            VIRTUAL_KEY(u16::try_from(key).unwrap_or_default()),
            VK_SHIFT
                | VK_CONTROL
                | VK_A
                | VK_C
                | VK_V
                | VK_X
                | VK_Y
                | VK_Z
                | VK_BACK
                | VK_DELETE
                | VK_LEFT
                | VK_RIGHT
                | VK_HOME
                | VK_END
        )
}

#[cfg(test)]
#[test]
fn editing_and_altgr_stay_in_the_player_but_app_shortcuts_leave_it() {
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        VK_BACK, VK_DELETE, VK_END, VK_HOME, VK_LEFT, VK_RIGHT,
    };
    for key in [VK_BACK, VK_DELETE, VK_LEFT, VK_RIGHT, VK_HOME, VK_END] {
        assert!(!papo_chord(u32::from(key.0), true, false));
    }
    for key in b"ACVXYZ" {
        assert!(!papo_chord(u32::from(*key), true, false));
    }
    for key in b"KQF" {
        let key = u32::from(*key);
        assert!(papo_chord(key, true, false));
        assert!(!papo_chord(key, true, true));
        assert!(!papo_chord(key, false, false));
    }
}

fn suppress_prompts(web: &ICoreWebView2) -> Result<()> {
    // SAFETY: synchronous registration on the UI apartment. No handler retains its arguments.
    unsafe {
        web.CallDevToolsProtocolMethod(
            windows::core::w!("Page.setInterceptFileChooserDialog"),
            windows::core::w!(r#"{"enabled":true,"cancel":true}"#),
            None,
        )?;
        let settings = web.Settings()?;
        settings.SetAreDefaultContextMenusEnabled(false)?;
        settings.SetAreDefaultScriptDialogsEnabled(false)?;
        settings.SetAreDevToolsEnabled(false)?;
        settings.SetIsWebMessageEnabled(false)?;
        settings.SetAreHostObjectsAllowed(false)?;
        settings.SetIsBuiltInErrorPageEnabled(false)?;
        let preferences = settings.cast::<ICoreWebView2Settings4>()?;
        preferences.SetIsPasswordAutosaveEnabled(false)?;
        preferences.SetIsGeneralAutofillEnabled(false)?;
        preferences.SetAreBrowserAcceleratorKeysEnabled(false)?;
        let mut token = 0;
        web.cast::<ICoreWebView2_10>()?
            .add_BasicAuthenticationRequested(
                &webview2_com::BasicAuthenticationRequestedEventHandler::create(Box::new(
                    |_, args| {
                        if let Some(args) = args {
                            args.SetCancel(true)?;
                        }
                        Ok(())
                    },
                )),
                &raw mut token,
            )?;
        web.cast::<ICoreWebView2_5>()?
            .add_ClientCertificateRequested(
                &webview2_com::ClientCertificateRequestedEventHandler::create(Box::new(
                    |_, args| {
                        if let Some(args) = args {
                            args.SetCancel(true)?;
                            args.SetHandled(true)?;
                        }
                        Ok(())
                    },
                )),
                &raw mut token,
            )?;
        web.cast::<ICoreWebView2_18>()?
            .add_LaunchingExternalUriScheme(
                &webview2_com::LaunchingExternalUriSchemeEventHandler::create(Box::new(
                    |_, args| {
                        if let Some(args) = args {
                            args.SetCancel(true)?;
                        }
                        Ok(())
                    },
                )),
                &raw mut token,
            )?;
    }
    Ok(())
}
