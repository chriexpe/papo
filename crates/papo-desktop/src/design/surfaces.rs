//! The surfaces views put under their elements (`docs/design.md` §5, Glass
//! and shadow): a floating pill's or panel's surface, glass or solid, with
//! its outline and its lift and contact shadows; the highlight a row takes
//! on one; and a chrome surface's fill. A glass surface is an effect slot
//! the window's compositor draws as a lens (`glass`), carrying what it
//! needs in its four effect floats (`GlassData`). The place glass floats
//! in, which stays while the glass comes and goes. How a floating surface
//! that isn't modal takes the pointer and the keyboard ([`Surfaces::floating`]).
//!
//! Owns how a surface is built from the look; the look's values are
//! `look`'s.

use rune::{Color, El, IntoPressHandler, Transition};

use super::look::Look;
use super::{CHROME_GRADIENT_DEGREES, ChromeFill, PILL_OUTLINE_PT, Theme};

/// The effect mark of a glass surface, which the window's compositor
/// draws as a lens (`glass`).
pub(crate) const GLASS_MARK: u32 = 0x9a55;

/// What a glass surface tells the compositor, in its four effect floats.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct GlassData {
    /// The Glass setting, above 0.
    pub(crate) glassy: f32,
    /// Glass blur, in points.
    pub(crate) blur_pt: f32,
    /// The surface's own colour, which tints the lens.
    pub(crate) tint: Color,
}

impl GlassData {
    /// Packed for `El::effect_data`: glassiness, blur, and the tint as its
    /// sRGB `0xRRGGBB` word, carried bit for bit.
    pub(crate) fn pack(self) -> [f32; 4] {
        // `Color::hex` is the sRGB `#rrggbbaa`; its colour part is the word.
        let word = u32::from_str_radix(&self.tint.hex()[1..7], 16).unwrap_or_default();
        [self.glassy, self.blur_pt, f32::from_bits(word), 0.0]
    }

    /// The glassiness, the blur and the tint's sRGB word, as packed.
    pub(crate) fn unpack(data: [f32; 4]) -> (f32, f32, u32) {
        (data[0], data[1], data[2].to_bits())
    }
}
/// The ink of a light theme's shadows (§5): `rgb(25,30,45)`, in Rune's
/// linear light.
const LIGHT_SHADOW_INK: Color = Color {
    r: 0.009_721_217,
    g: 0.012_983_032,
    b: 0.026_241_222,
    a: 1.0,
};
/// The soft lift: offset and blur in points at depth ×1, and its opacity on
/// OLED, the other dark themes and light themes.
const SHADOW_LIFT: (f32, f32) = (7.0, 24.0);
const SHADOW_LIFT_ALPHA: (f32, f32, f32) = (0.60, 0.40, 0.10);
/// The tight contact shadow, likewise, on dark and light themes.
const SHADOW_CONTACT: (f32, f32) = (1.0, 3.0);
const SHADOW_CONTACT_ALPHA: (f32, f32) = (0.30, 0.08);
/// The depth past which a shadow's opacity stops growing (the mock's cap).
const SHADOW_ALPHA_DEPTH_CAP: f32 = 1.3;

impl Look {
    /// The highlight `target` (`surface.hover`, `surface.selected`) for a
    /// row or button on a pill, a menu or a header panel: on glass a tint
    /// that lands on `target` over the pill's colour, so what is behind
    /// shows through it (`tint`); solid, `target` itself.
    pub(crate) fn on_pill(&self, target: Color) -> Color {
        self.on_floating(self.palette.surface_pill, target)
    }

    /// As [`Look::on_pill`], on the settings panel.
    pub(crate) fn on_panel(&self, target: Color) -> Color {
        self.on_floating(self.palette.surface_panel, target)
    }

    fn on_floating(&self, base: Color, target: Color) -> Color {
        if self.glass.glassy > 0.0 {
            super::tint::tint_over(base, target)
        } else {
            target
        }
    }

    /// A floating pill's surface on `el` (§5): glass (the pill colour,
    /// translucent, over a blur of what is behind it) or solid, its
    /// outline, and the lift and contact shadows at the depth setting.
    fn pill_surface(&self, el: El) -> El {
        self.floating_surface(el, self.palette.surface_pill)
    }

    /// The settings panel's surface (§8): as a pill's, in the panel's own
    /// colour (the sidebar's on dark themes).
    fn panel_surface(&self, el: El) -> El {
        self.floating_surface(el, self.palette.surface_panel)
    }

    /// A floating surface of `colour`: glass or solid, outline, shadows.
    fn floating_surface(&self, el: El, colour: Color) -> El {
        let palette = &self.palette;
        let el = if self.glass.glassy > 0.0 {
            // The compositor draws the lens here, from a copy of what is
            // behind, tinted by the surface's colour.
            let data = GlassData {
                glassy: self.glass.glassy,
                blur_pt: self.glass.blur_pt,
                tint: colour,
            };
            // The outline is drawn after the lens (an outline, inset by
            // its width, where a solid surface has its border), so the
            // edge is the same at every Glass value.
            // The lens fades with the surface (`effect_applies_opacity`), so
            // the surface's own entrance and exit never isolate it from the
            // window behind it.
            el.effect(GLASS_MARK)
                .effect_backdrop(true)
                .effect_applies_opacity(true)
                .effect_data(data.pack())
                .outline(PILL_OUTLINE_PT, -PILL_OUTLINE_PT, palette.line_pill)
        } else {
            el.fill(colour).border(PILL_OUTLINE_PT, palette.line_pill)
        };
        // A floating surface covers what is under it: Rune lights a hover
        // group (a message row) whose box holds the pointer unless another
        // group is over it there, so the surface is one, and the rows the
        // conversation scrolls under it don't light through it.
        self.shadows(el.hover_group())
    }

    /// The lift and contact shadows at the depth setting; none at 0.
    fn shadows(&self, el: El) -> El {
        let depth = self.glass.shadow_depth;
        if depth <= 0.001 {
            return el;
        }
        let dark = self.theme.is_dark();
        let ink = if dark { Color::BLACK } else { LIGHT_SHADOW_INK };
        let alpha = depth.min(SHADOW_ALPHA_DEPTH_CAP);
        let lift = match self.theme {
            Theme::Oled => SHADOW_LIFT_ALPHA.0,
            _ if dark => SHADOW_LIFT_ALPHA.1,
            _ => SHADOW_LIFT_ALPHA.2,
        };
        let contact = if dark {
            SHADOW_CONTACT_ALPHA.0
        } else {
            SHADOW_CONTACT_ALPHA.1
        };
        el.shadow(
            SHADOW_LIFT.0 * depth,
            SHADOW_LIFT.1 * depth,
            ink.alpha(lift * alpha),
        )
        .shadow(
            SHADOW_CONTACT.0,
            SHADOW_CONTACT.1 * depth,
            ink.alpha(contact * alpha),
        )
    }
}

/// Where the keyboard goes when a floating surface is pressed.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum PressedKeyboard {
    /// It stays where it was: a field inside or beside the surface keeps its typing.
    StaysWhereItWas,
    /// The surface takes it: a panel whose own keys move through it.
    TakenBySurface,
}

/// The surfaces a view puts under its elements, as builder steps.
pub(crate) trait Surfaces {
    /// A floating pill's surface: glass or solid, outline and shadows.
    fn pill_surface(self, look: &Look) -> Self;
    /// The settings panel's surface: a pill's, in the panel colour.
    fn panel_surface(self, look: &Look) -> Self;
    /// A chrome surface (the rail, a sidebar): its colour, or the
    /// background colours' gradient across it.
    fn chrome_fill(self, fill: &ChromeFill) -> Self;
    /// This place, holding `glass` (each element with a glass surface) while it shows.
    ///
    /// The place stays, shown or not, and never fades: Rune fades every removal, and a fading
    /// place would put its glass in a layer of its own, away from the window behind it, where
    /// it draws solid. So the glass is what leaves, fading out with its own lens. Empty, it
    /// draws nothing, takes no pointer and is not read.
    fn holding_glass(self, glass: impl IntoIterator<Item = El>) -> Self;
    /// A floating surface that isn't modal: a picker, a panel, a pill over the conversation.
    /// Its whole rect is the surface's, so the pointer over it never reaches what is beneath
    /// (no hover, press, right click or wheel there), and a press on it is never a press
    /// outside, which closes the other surfaces. `keyboard` says where the keyboard goes at a
    /// press; a press on the background does nothing else, and assistive technology is
    /// offered no action for it. `S` is the app's state. Modal surfaces get all of this from
    /// Rune's modal isolation and don't call it.
    fn floating<S: 'static>(self, keyboard: PressedKeyboard) -> Self;
    /// [`Surfaces::floating`], where a press on the background runs `press`.
    fn floating_pressed<M>(
        self,
        keyboard: PressedKeyboard,
        press: impl IntoPressHandler<M>,
    ) -> Self;
}

impl Surfaces for El {
    fn pill_surface(self, look: &Look) -> El {
        look.pill_surface(self)
    }

    fn panel_surface(self, look: &Look) -> El {
        look.panel_surface(self)
    }

    fn chrome_fill(self, fill: &ChromeFill) -> El {
        let el = self.fill(fill.first());
        match fill.gradient() {
            Some(stops) => el.linear_gradient(CHROME_GRADIENT_DEGREES, stops),
            None => el,
        }
    }

    fn holding_glass(self, glass: impl IntoIterator<Item = El>) -> El {
        let glass: Vec<El> = glass.into_iter().collect();
        let place = self.transition(Transition::identity());
        if glass.is_empty() {
            place.a11y_hidden()
        } else {
            place.children(glass)
        }
    }

    fn floating<S: 'static>(self, keyboard: PressedKeyboard) -> El {
        match keyboard {
            // A focusable element is already the target of every press over it.
            PressedKeyboard::TakenBySurface => self.focusable(true),
            // A press that does nothing is no action to offer.
            PressedKeyboard::StaysWhereItWas => self
                .floating_pressed(keyboard, |_: &mut S| {})
                .a11y_actions(&[]),
        }
    }

    fn floating_pressed<M>(self, keyboard: PressedKeyboard, press: impl IntoPressHandler<M>) -> El {
        // Rune makes an element a pointer target only through a handler. A background press
        // is the one that holds hover, both presses and the wheel without making a button.
        let surface = self.on_background_press(press);
        match keyboard {
            PressedKeyboard::StaysWhereItWas => surface.preserve_focus_on_press(true),
            // After the background press, which leaves the element unfocusable.
            PressedKeyboard::TakenBySurface => surface.focusable(true),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::GlassData;

    #[test]
    fn a_glass_slot_carries_its_settings_and_its_tint_to_the_byte() {
        let data = GlassData {
            glassy: 0.5,
            blur_pt: 16.0,
            tint: rune::Color {
                r: 0.0,
                g: 0.5,
                b: 1.0,
                a: 1.0,
            },
        }
        .pack();
        let (glassy, blur_pt, word) = GlassData::unpack(data);
        assert_eq!((glassy, blur_pt), (0.5, 16.0));
        // Linear 0.5 is sRGB 0xbc.
        assert_eq!(word, 0x0000_bcff);
    }
}
