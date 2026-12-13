//! A provider page's `WKWebView`, with Papo's input rules over `AppKit`'s (`docs/design.md`
//! §15.3–§15.5, as `link_cards::player` keeps them on Linux):
//! - the wheel scrolls the conversation while the page is in its row, and is the page's only in
//!   the viewer;
//! - a secondary click (or a Control-click) opens the card's menu, never the page's or WebKit's;
//! - the first Esc is Papo's (it leaves the page, or closes the viewer);
//! - ⌘ chords are Papo's (its menus and keys), except the text ones a page's field needs;
//! - a file dropped over the page attaches to the message, never reaching the provider;
//! - a press or a key is the person using the player (`PageEvent::Used`), and lets the page
//!   open the browser or the viewer right after.
//!
//! What Papo takes goes to the next responder: Rune's view, which hears it at the pointer as if
//! no page were there. Owns those rules only; the page's loading is `delegate`'s.

use std::rc::Rc;

use objc2::rc::Retained;
use objc2::runtime::Bool;
use objc2::{DefinedClass, MainThreadMarker, MainThreadOnly, define_class, msg_send};
use objc2_app_kit::{NSEvent, NSEventModifierFlags, NSEventType, NSMenu, NSResponder, NSView};
use objc2_core_foundation::CGRect;
use objc2_foundation::NSObject;
use objc2_web_kit::{WKWebView, WKWebViewConfiguration};

use super::PageState;

/// Esc's virtual key code (`kVK_Escape`).
const ESCAPE_KEY_CODE: u16 = 53;

define_class!(
    /// A provider page's view: a `WKWebView` that leaves Papo's input to Papo.
    #[unsafe(super(WKWebView, NSView, NSResponder, NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "PapoProviderPageView"]
    #[ivars = Rc<PageState>]
    pub(super) struct PageView;

    impl PageView {
        #[unsafe(method(scrollWheel:))]
        fn scroll_wheel(&self, event: &NSEvent) {
            if self.ivars().in_viewer.get() {
                // SAFETY: `WKWebView`'s own handling, on the main thread.
                unsafe {
                    let _: () = msg_send![super(self), scrollWheel: event];
                }
            } else if let Some(next) = self.next() {
                next.scrollWheel(event);
            }
        }

        #[unsafe(method(rightMouseDown:))]
        fn right_mouse_down(&self, event: &NSEvent) {
            if let Some(next) = self.next() {
                next.rightMouseDown(event);
            }
        }

        #[unsafe(method(rightMouseUp:))]
        fn right_mouse_up(&self, event: &NSEvent) {
            if let Some(next) = self.next() {
                next.rightMouseUp(event);
            }
        }

        #[unsafe(method(mouseDown:))]
        fn mouse_down(&self, event: &NSEvent) {
            // A Control-click is the Mac's secondary click: the card's menu, as a right click.
            if event.modifierFlags().contains(NSEventModifierFlags::Control) {
                self.ivars().control_click.set(true);
                if let (Some(next), Some(secondary)) =
                    (self.next(), secondary(event, NSEventType::RightMouseDown))
                {
                    next.rightMouseDown(&secondary);
                }
                return;
            }
            self.ivars().used(event.timestamp());
            // SAFETY: `WKWebView`'s own handling, on the main thread.
            unsafe {
                let _: () = msg_send![super(self), mouseDown: event];
            }
        }

        #[unsafe(method(mouseUp:))]
        fn mouse_up(&self, event: &NSEvent) {
            if self.ivars().control_click.replace(false) {
                if let (Some(next), Some(secondary)) =
                    (self.next(), secondary(event, NSEventType::RightMouseUp))
                {
                    next.rightMouseUp(&secondary);
                }
                return;
            }
            // SAFETY: `WKWebView`'s own handling, on the main thread.
            unsafe {
                let _: () = msg_send![super(self), mouseUp: event];
            }
        }

        #[unsafe(method(keyDown:))]
        fn key_down(&self, event: &NSEvent) {
            // Esc, and a ⌘ chord no menu took, are Papo's (Linux: `Key::Command` never reaches
            // the page).
            if is_papos_key(event) {
                if let Some(next) = self.next() {
                    next.keyDown(event);
                }
                return;
            }
            if !event.isARepeat() {
                self.ivars().used(event.timestamp());
            }
            // SAFETY: `WKWebView`'s own handling, on the main thread.
            unsafe {
                let _: () = msg_send![super(self), keyDown: event];
            }
        }

        #[unsafe(method(keyUp:))]
        fn key_up(&self, event: &NSEvent) {
            if is_papos_key(event) {
                if let Some(next) = self.next() {
                    next.keyUp(event);
                }
                return;
            }
            // SAFETY: `WKWebView`'s own handling, on the main thread.
            unsafe {
                let _: () = msg_send![super(self), keyUp: event];
            }
        }

        #[unsafe(method(performKeyEquivalent:))]
        fn perform_key_equivalent(&self, event: &NSEvent) -> Bool {
            if !is_text_chord(event) {
                // Not the page's: the window goes on to Papo's menus and keys.
                return Bool::NO;
            }
            // SAFETY: `WKWebView`'s own handling, on the main thread.
            unsafe { msg_send![super(self), performKeyEquivalent: event] }
        }

        #[unsafe(method(willOpenMenu:withEvent:))]
        fn will_open_menu(&self, menu: &NSMenu, _event: &NSEvent) {
            // Whatever still asks WebKit for its own menu gets none: the card's menu is Papo's.
            menu.removeAllItems();
        }
    }
);

impl PageView {
    /// A page view in `frame`, loading nothing yet.
    pub(super) fn new(
        mtm: MainThreadMarker,
        frame: CGRect,
        configuration: &WKWebViewConfiguration,
        state: Rc<PageState>,
    ) -> Retained<PageView> {
        let this = PageView::alloc(mtm).set_ivars(state);
        // SAFETY: `WKWebView`'s designated initialiser, with a live configuration, on the main
        // thread.
        let view: Retained<PageView> =
            unsafe { msg_send![super(this), initWithFrame: frame, configuration: configuration] };
        // A file dropped over the page attaches to the message, as on Linux; the provider's
        // page never sees it.
        view.unregisterDraggedTypes();
        view
    }

    /// Rune's side of the responder chain.
    fn next(&self) -> Option<Retained<NSResponder>> {
        // SAFETY: a live view's next responder, on the main thread.
        unsafe { self.nextResponder() }
    }
}

/// Whether `event` is Papo's even while the page has the keyboard: Esc, or a ⌘ chord that isn't
/// a text one.
fn is_papos_key(event: &NSEvent) -> bool {
    let command = event
        .modifierFlags()
        .contains(NSEventModifierFlags::Command);
    event.keyCode() == ESCAPE_KEY_CODE || (command && !is_text_chord(event))
}

/// `event`, a Control-click, as the secondary button's `kind`, without Control.
fn secondary(event: &NSEvent, kind: NSEventType) -> Option<Retained<NSEvent>> {
    NSEvent::mouseEventWithType_location_modifierFlags_timestamp_windowNumber_context_eventNumber_clickCount_pressure(
        kind,
        event.locationInWindow(),
        event.modifierFlags().difference(NSEventModifierFlags::Control),
        event.timestamp(),
        event.windowNumber(),
        None,
        event.eventNumber(),
        event.clickCount(),
        event.pressure(),
    )
}

/// Whether `event` is a ⌘ chord a field in the page needs (cut, copy, paste, select all, undo,
/// redo), with nothing but Shift beside ⌘.
fn is_text_chord(event: &NSEvent) -> bool {
    let flags = event.modifierFlags();
    let others = NSEventModifierFlags::Control | NSEventModifierFlags::Option;
    if !flags.contains(NSEventModifierFlags::Command) || flags.intersects(others) {
        return false;
    }
    let Some(key) = event.charactersIgnoringModifiers() else {
        return false;
    };
    matches!(
        key.to_string().to_lowercase().as_str(),
        "x" | "c" | "v" | "a" | "z"
    )
}
