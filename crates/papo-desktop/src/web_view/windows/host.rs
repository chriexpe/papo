//! Bind WebView2 directly to Rune's `DirectComposition` visual. Rune moves
//! and clips the visual in the same commit as its canvas. There is no child
//! window above the UI and no separate hit-test tree or drop target.

use std::cell::Cell;
use std::rc::Rc;

use webview2_com::Microsoft::Web::WebView2::Win32::{
    COREWEBVIEW2_MOUSE_EVENT_KIND_HORIZONTAL_WHEEL as HORIZONTAL,
    COREWEBVIEW2_MOUSE_EVENT_KIND_LEAVE as LEAVE,
    COREWEBVIEW2_MOUSE_EVENT_KIND_LEFT_BUTTON_DOWN as DOWN,
    COREWEBVIEW2_MOUSE_EVENT_KIND_LEFT_BUTTON_UP as UP, COREWEBVIEW2_MOUSE_EVENT_KIND_MOVE as MOVE,
    COREWEBVIEW2_MOUSE_EVENT_KIND_WHEEL as WHEEL, COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS,
    COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC, ICoreWebView2CompositionController,
    ICoreWebView2Controller, ICoreWebView2Controller4,
};
use windows::Win32::Foundation::{E_FAIL, HWND, POINT, RECT};
use windows::Win32::Graphics::DirectComposition::{IDCompositionDevice, IDCompositionVisual};
use windows::Win32::UI::Input::KeyboardAndMouse::{GetFocus, SetFocus};
use windows::Win32::UI::WindowsAndMessaging::IsChild;
use windows::core::{Interface, Result};

use super::super::PageInput;
use super::{Page, PageEvent};

pub(super) struct Host {
    pub(super) controller: ICoreWebView2Controller,
    view: ICoreWebView2CompositionController,
    generation: Cell<u64>,
    bounds: Cell<RECT>,
    down: Cell<bool>,
    focused: Rc<Cell<bool>>,
}

impl Host {
    pub(super) fn attach(
        page: &Rc<Page>,
        controller: &ICoreWebView2Controller,
        view: &ICoreWebView2CompositionController,
    ) -> Result<Self> {
        let focused = Rc::new(Cell::new(false));
        let host = Self {
            controller: controller.clone(),
            view: view.clone(),
            generation: Cell::new(0),
            bounds: Cell::default(),
            down: Cell::new(false),
            focused: Rc::clone(&focused),
        };
        // SAFETY: the visual and all controller callbacks live on this STA.
        unsafe {
            controller
                .cast::<ICoreWebView2Controller4>()?
                .SetAllowExternalDrop(false)?;
            let mut token = 0;
            controller.add_LostFocus(
                &webview2_com::FocusChangedEventHandler::create(Box::new(move |_, _| {
                    focused.set(false);
                    Ok(())
                })),
                &raw mut token,
            )?;
            let weak = Rc::downgrade(page);
            view.add_CursorChanged(
                &webview2_com::CursorChangedEventHandler::create(Box::new(move |sender, _| {
                    if let (Some(page), Some(view)) = (weak.upgrade(), sender) {
                        let mut id = 0;
                        view.SystemCursorId(&raw mut id)?;
                        let name = match id {
                            32649 => "pointer",     // IDC_HAND
                            32513 => "text",        // IDC_IBEAM
                            32648 => "not-allowed", // IDC_NO
                            _ => "default",
                        };
                        page.tell(PageEvent::Cursor(name.into()));
                    }
                    Ok(())
                })),
                &raw mut token,
            )?;
        }
        host.sync(page)?;
        Ok(host)
    }

    pub(super) fn sync(&self, page: &Page) -> Result<()> {
        let target = &page.spec.target;
        let generation = target.dcomp_generation();
        // SAFETY: Rune owns both COM pointers. Borrow them only within this
        // frame on the UI thread and reacquire after any device change.
        unsafe {
            if self.generation.get() != generation {
                if generation == 0 {
                    self.view.SetRootVisualTarget(None)?;
                } else {
                    let visual = target.dcomp_visual().ok_or(E_FAIL)?;
                    let device = target.dcomp_device().ok_or(E_FAIL)?;
                    let root = IDCompositionVisual::from_raw_borrowed(&visual).ok_or(E_FAIL)?;
                    let device = IDCompositionDevice::from_raw_borrowed(&device).ok_or(E_FAIL)?;
                    self.view.SetRootVisualTarget(root)?;
                    device.Commit()?;
                }
                self.generation.set(generation);
            }
            let [width, height] = page.pixels.get();
            let bounds = RECT {
                right: pixel(width).max(1),
                bottom: pixel(height).max(1),
                ..Default::default()
            };
            if self.bounds.get() != bounds {
                self.controller.SetBounds(bounds)?;
                self.bounds.set(bounds);
            }
        }
        Ok(())
    }

    pub(super) fn focus(&self, on: bool) {
        // SAFETY: only return focus if it is still in the controller's window tree.
        unsafe {
            if on {
                if !self.focused.get()
                    && self
                        .controller
                        .MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC)
                        .is_ok()
                {
                    self.focused.set(true);
                }
            } else if self.focused.replace(false) {
                let mut root = HWND::default();
                if self.controller.ParentWindow(&raw mut root).is_ok()
                    && IsChild(root, GetFocus()).as_bool()
                {
                    let _ = SetFocus(Some(root));
                }
            }
        }
    }

    pub(super) fn input(&self, input: PageInput, scale: f32, viewer: bool) {
        let point = |x: f32, y: f32| POINT {
            x: pixel(x * scale),
            y: pixel(y * scale),
        };
        let send = |kind, pos, delta: i32| {
            let keys =
                COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS(i32::from(self.down.get() && kind != LEAVE));
            // SAFETY: calls are synchronous on the controller's UI apartment.
            unsafe {
                let _ = self
                    .view
                    .SendMouseInput(kind, keys, delta.cast_unsigned(), pos);
            }
        };
        match input {
            PageInput::Down { x, y, .. } => {
                self.focus(true);
                self.down.set(true);
                send(DOWN, point(x, y), 0);
            }
            PageInput::Move { x, y } => send(MOVE, point(x, y), 0),
            PageInput::Up { x, y, .. } => {
                self.down.set(false);
                send(UP, point(x, y), 0);
            }
            PageInput::Leave => send(LEAVE, POINT::default(), 0),
            PageInput::Wheel {
                x,
                y,
                dx,
                dy,
                ticks,
                precise,
            } if viewer => {
                let vertical = wheel_delta(dy, ticks, precise);
                for (kind, delta) in [(WHEEL, vertical), (HORIZONTAL, dx)] {
                    if delta != 0.0 {
                        send(kind, point(x, y), pixel(delta));
                    }
                }
            }
            // The focused controller receives keys directly. Rune scrolls the inline row.
            PageInput::Wheel { .. } | PageInput::Key(_) => {}
        }
    }
}

#[expect(
    clippy::cast_possible_truncation,
    reason = "rounded physical pixels in Win32 coordinates"
)]
fn pixel(value: f32) -> i32 {
    value.round() as i32
}

impl Drop for Host {
    fn drop(&mut self) {
        // SAFETY: release the binding before the native slot and STA go away.
        unsafe {
            let _ = self.view.SetRootVisualTarget(None);
            let _ = self.controller.Close();
        }
    }
}

// Rune's points already account for the user's scroll-lines setting.
// For a vertical notch WebView2 must apply that preference just once.
fn wheel_delta(dy: f32, ticks: Option<f32>, precise: bool) -> f32 {
    if !precise
        && dy != 0.0
        && let Some(n) = ticks
    {
        return n * 120.0;
    }
    -dy
}

#[cfg(test)]
#[test]
fn one_wheel_notch_is_independent_of_scroll_lines_and_precise_motion_is_preserved() {
    for dy in [16.0, 48.0, 120.0] {
        assert_eq!(pixel(wheel_delta(dy, Some(-1.0), false)), -120);
    }
    assert_eq!(pixel(wheel_delta(-3.0, None, true)), 3);
    assert_eq!(pixel(wheel_delta(0.0, Some(-1.0), false)), 0);
}
