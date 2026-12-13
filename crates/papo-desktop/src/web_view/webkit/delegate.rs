//! The answers to WebKit's questions about a provider page (`docs/design.md` §15.3), the same as
//! WPE's (`policy`): navigations and responses by `navigation`'s rules; the player's document
//! arriving and failing; and no dialog, file chooser, new window, login prompt, camera or
//! microphone ever shown. The script messages `media` reads arrive here too.
//!
//! Owns the delegate object and turning WebKit's callbacks into `PageEvent`s.

use std::rc::Rc;

use objc2::rc::Retained;
use objc2::runtime::{Bool, NSObjectProtocol};
use objc2::{DefinedClass, MainThreadMarker, MainThreadOnly, define_class, msg_send};
use objc2_foundation::{
    NSArray, NSError, NSHTTPURLResponse, NSObject, NSString, NSURL, NSURLAuthenticationChallenge,
    NSURLAuthenticationMethodServerTrust, NSURLCredential, NSURLErrorCancelled, NSURLErrorDomain,
    NSURLSessionAuthChallengeDisposition,
};
use objc2_web_kit::{
    WKFrameInfo, WKMediaCaptureType, WKNavigation, WKNavigationAction, WKNavigationActionPolicy,
    WKNavigationDelegate, WKNavigationResponse, WKNavigationResponsePolicy, WKOpenPanelParameters,
    WKPermissionDecision, WKScriptMessage, WKScriptMessageHandler, WKSecurityOrigin, WKUIDelegate,
    WKUserContentController, WKWebView, WKWebViewConfiguration, WKWindowFeatures,
};

use super::super::navigation::{self, Decision, Navigation, Response, Target};
use super::{PageState, media};
use crate::web_view::PageEvent;

define_class!(
    /// What WebKit asks about one page.
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "PapoProviderPageDelegate"]
    #[ivars = Rc<PageState>]
    pub(super) struct PageDelegate;

    unsafe impl NSObjectProtocol for PageDelegate {}

    unsafe impl WKNavigationDelegate for PageDelegate {
        #[unsafe(method(webView:decidePolicyForNavigationAction:decisionHandler:))]
        fn decide_action(
            &self,
            _web_view: &WKWebView,
            action: &WKNavigationAction,
            decision_handler: &block2::DynBlock<dyn Fn(WKNavigationActionPolicy)>,
        ) {
            let allowed = self.action_allowed(action);
            decision_handler.call((if allowed {
                WKNavigationActionPolicy::Allow
            } else {
                WKNavigationActionPolicy::Cancel
            },));
        }

        #[unsafe(method(webView:decidePolicyForNavigationResponse:decisionHandler:))]
        fn decide_response(
            &self,
            _web_view: &WKWebView,
            response: &WKNavigationResponse,
            decision_handler: &block2::DynBlock<dyn Fn(WKNavigationResponsePolicy)>,
        ) {
            let allowed = self.response_allowed(response);
            decision_handler.call((if allowed {
                WKNavigationResponsePolicy::Allow
            } else {
                WKNavigationResponsePolicy::Cancel
            },));
        }

        // The player's document has loaded, not merely started to: its box shows the page, not
        // WebKit's empty background.
        #[unsafe(method(webView:didFinishNavigation:))]
        fn did_finish(&self, _web_view: &WKWebView, _navigation: Option<&WKNavigation>) {
            let state = self.ivars();
            if !state.painted.replace(true) {
                state.tell(PageEvent::Painted);
            }
        }

        #[unsafe(method(webView:didFailProvisionalNavigation:withError:))]
        fn did_fail_provisional(
            &self,
            _web_view: &WKWebView,
            _navigation: Option<&WKNavigation>,
            error: &NSError,
        ) {
            self.load_failed(error);
        }

        #[unsafe(method(webView:didFailNavigation:withError:))]
        fn did_fail(
            &self,
            _web_view: &WKWebView,
            _navigation: Option<&WKNavigation>,
            error: &NSError,
        ) {
            self.load_failed(error);
        }

        #[unsafe(method(webViewWebContentProcessDidTerminate:))]
        fn process_ended(&self, _web_view: &WKWebView) {
            self.ivars().tell(PageEvent::Failed);
        }

        #[unsafe(method(webView:didReceiveAuthenticationChallenge:completionHandler:))]
        fn authentication(
            &self,
            _web_view: &WKWebView,
            challenge: &NSURLAuthenticationChallenge,
            completion_handler: &block2::DynBlock<
                dyn Fn(NSURLSessionAuthChallengeDisposition, *mut NSURLCredential),
            >,
        ) {
            // The server's certificate is checked as usual; a login is never asked.
            // SAFETY: a static WebKit's Foundation defines.
            let trust = unsafe { NSURLAuthenticationMethodServerTrust };
            let disposition = if *challenge.protectionSpace().authenticationMethod() == *trust {
                NSURLSessionAuthChallengeDisposition::PerformDefaultHandling
            } else {
                NSURLSessionAuthChallengeDisposition::CancelAuthenticationChallenge
            };
            completion_handler.call((disposition, std::ptr::null_mut()));
        }
    }

    unsafe impl WKUIDelegate for PageDelegate {
        #[unsafe(method_id(webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:))]
        fn new_window(
            &self,
            _web_view: &WKWebView,
            _configuration: &WKWebViewConfiguration,
            action: &WKNavigationAction,
            _features: &WKWindowFeatures,
        ) -> Option<Retained<WKWebView>> {
            // Never a window of its own (`window.open`, a `target=_blank` link): one the person
            // asked for opens in the browser.
            self.decided(action, Some(Target::NewWindow));
            None
        }

        #[unsafe(method(webView:runOpenPanelWithParameters:initiatedByFrame:completionHandler:))]
        fn file_chooser(
            &self,
            _web_view: &WKWebView,
            _parameters: &WKOpenPanelParameters,
            _frame: &WKFrameInfo,
            completion_handler: &block2::DynBlock<dyn Fn(*mut NSArray<NSURL>)>,
        ) {
            completion_handler.call((std::ptr::null_mut(),));
        }

        #[unsafe(method(webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:))]
        fn capture(
            &self,
            _web_view: &WKWebView,
            _origin: &WKSecurityOrigin,
            _frame: &WKFrameInfo,
            _kind: WKMediaCaptureType,
            decision_handler: &block2::DynBlock<dyn Fn(WKPermissionDecision)>,
        ) {
            decision_handler.call((WKPermissionDecision::Deny,));
        }

        #[unsafe(method(webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:))]
        fn alert(
            &self,
            _web_view: &WKWebView,
            _message: &NSString,
            _frame: &WKFrameInfo,
            completion_handler: &block2::DynBlock<dyn Fn()>,
        ) {
            completion_handler.call(());
        }

        #[unsafe(method(webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:))]
        fn confirm(
            &self,
            _web_view: &WKWebView,
            _message: &NSString,
            _frame: &WKFrameInfo,
            completion_handler: &block2::DynBlock<dyn Fn(Bool)>,
        ) {
            completion_handler.call((Bool::NO,));
        }

        #[unsafe(method(webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:))]
        fn prompt(
            &self,
            _web_view: &WKWebView,
            _prompt: &NSString,
            _default_text: Option<&NSString>,
            _frame: &WKFrameInfo,
            completion_handler: &block2::DynBlock<dyn Fn(*mut NSString)>,
        ) {
            completion_handler.call((std::ptr::null_mut(),));
        }
    }

    unsafe impl WKScriptMessageHandler for PageDelegate {
        #[unsafe(method(userContentController:didReceiveScriptMessage:))]
        fn script_message(
            &self,
            _controller: &WKUserContentController,
            message: &WKScriptMessage,
        ) {
            media::received(self.ivars(), message, self.mtm());
        }
    }
);

impl PageDelegate {
    pub(super) fn new(mtm: MainThreadMarker, state: Rc<PageState>) -> Retained<PageDelegate> {
        let this = PageDelegate::alloc(mtm).set_ivars(state);
        // SAFETY: `NSObject`'s initialiser, on the main thread.
        unsafe { msg_send![super(this), init] }
    }

    /// Whether `action` may load, telling the shell what follows from it.
    fn action_allowed(&self, action: &WKNavigationAction) -> bool {
        self.decided(action, None)
    }

    /// Decides `action` (as `target`, else where it would load) and carries the decision out;
    /// whether it may load.
    fn decided(&self, action: &WKNavigationAction, target: Option<Target>) -> bool {
        let state = self.ivars();
        if state.closed.get() {
            return false;
        }
        // SAFETY: the action WebKit lent for this call, on the main thread.
        let (target, address, download) = unsafe {
            let target = target.unwrap_or_else(|| match action.targetFrame() {
                None => Target::NewWindow,
                Some(frame) if frame.isMainFrame() => Target::MainFrame,
                Some(_) => Target::Subframe,
            });
            let address = action
                .request()
                .URL()
                .and_then(|url| url.absoluteString())
                .map(|address| address.to_string())
                .unwrap_or_default();
            (target, address, action.shouldPerformDownload())
        };
        let asked = Navigation {
            target,
            address: &address,
            gesture: state.recent_gesture(),
            download,
            painted: state.painted.get(),
        };
        let keeps = |address: &str| (state.keeps)(address);
        match navigation::decide(&asked, keeps) {
            Decision::Allow => true,
            Decision::Refuse => false,
            Decision::Browser(address) => {
                if state.take_gesture() {
                    state.tell(PageEvent::OpenInBrowser(address));
                }
                false
            }
            Decision::Fail => {
                state.tell(PageEvent::Failed);
                false
            }
        }
    }

    /// Whether `response` may show, failing the player when its own document can't.
    fn response_allowed(&self, response: &WKNavigationResponse) -> bool {
        let state = self.ivars();
        // SAFETY: the response WebKit lent for this call, on the main thread.
        let (main_frame, can_show, url_response) = unsafe {
            (
                response.isForMainFrame(),
                response.canShowMIMEType(),
                response.response(),
            )
        };
        let address = url_response
            .URL()
            .and_then(|url| url.absoluteString())
            .map(|address| address.to_string())
            .unwrap_or_default();
        let http = url_response.downcast_ref::<NSHTTPURLResponse>();
        let attachment = http
            .and_then(|http| {
                http.valueForHTTPHeaderField(&NSString::from_str("Content-Disposition"))
            })
            .is_some_and(|disposition| {
                disposition
                    .to_string()
                    .to_ascii_lowercase()
                    .starts_with("attachment")
            });
        let status = http.and_then(|http| u16::try_from(http.statusCode()).ok());
        let shown = Response {
            main_frame,
            address: &address,
            can_show,
            attachment,
            status,
            painted: state.painted.get(),
        };
        let keeps = |address: &str| (state.keeps)(address);
        match navigation::decide_response(&shown, keeps) {
            Decision::Allow => true,
            Decision::Fail => {
                state.tell(PageEvent::Failed);
                false
            }
            Decision::Refuse | Decision::Browser(_) => false,
        }
    }

    /// A load failed with `error`: before the player's document arrived, the player failed;
    /// after, it was a navigation refused or stopped, and the player stays.
    fn load_failed(&self, error: &NSError) {
        let state = self.ivars();
        // SAFETY: a static Foundation defines.
        let cancelled =
            *error.domain() == *unsafe { NSURLErrorDomain } && error.code() == NSURLErrorCancelled;
        if !cancelled && !state.painted.get() {
            state.tell(PageEvent::Failed);
        }
    }
}
