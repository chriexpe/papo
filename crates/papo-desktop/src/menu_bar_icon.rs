//! Papo's icon in the macOS menu bar (`docs/papo-desktop.md`, D12 decided): the
//! speech bubble with the gamepad cut out (`assets/menu-bar/papo-glyph.svg`), one
//! colour, handed to macOS as a template image so it turns black or white with the
//! menu bar. Mentions and direct messages show as a number beside it, in the menu
//! bar's own font ([`title`]); anything else unread is a dot in the glyph's top-right
//! corner, parted from the bubble by a clear ring.
//!
//! Owns the glyph's pixels and the words beside it. What the mark says is `badges`'
//! [`Mark`]; setting them on the tray is the shell's (`shell/system_tray`).

use rune::TrayIcon;

use crate::badges::Mark;

/// The glyph's drawing, an 18 pt square.
const GLYPH_SVG: &str = include_str!("../assets/menu-bar/papo-glyph.svg");
/// The icon's side in points: the menu bar's usual glyph size.
const SIDE_PT: u32 = 18;
/// [`SIDE_PT`] as the tray takes a point size.
const SIDE_PT_F32: f32 = 18.0;
/// The dot's centre and radius, and the clear ring's radius around it, in points.
const DOT_CX_PT: f32 = 15.6;
const DOT_CY_PT: f32 = 2.6;
const DOT_RADIUS_PT: f32 = 1.9;
const RING_RADIUS_PT: f32 = 2.7;

/// The template icon for `mark`, at 1x and 2x; none when the glyph can't be drawn.
pub(crate) fn icon(mark: &Mark) -> Option<TrayIcon> {
    let svg = glyph_svg(*mark == Mark::Dot);
    let one = render(&svg, SIDE_PT)?;
    let two = render(&svg, 2 * SIDE_PT)?;
    Some(
        TrayIcon::rgba(SIDE_PT, SIDE_PT, one)
            .with_rgba(2 * SIDE_PT, 2 * SIDE_PT, two)
            // Else macOS fits it to the bar's thickness (about 22 pt) and blurs it.
            .point_size(SIDE_PT_F32, SIDE_PT_F32)
            .template(true),
    )
}

/// The words beside the icon: the count for mentions and direct messages, else none.
pub(crate) fn title(mark: &Mark) -> String {
    match mark {
        Mark::Count(count) => count.clone(),
        Mark::Nothing | Mark::Dot => String::new(),
    }
}

/// The glyph, with the dot and its clear ring when `dot`.
fn glyph_svg(dot: bool) -> String {
    if !dot {
        return GLYPH_SVG.to_owned();
    }
    // The ring is cut out of the glyph with a mask, then the dot is drawn in it.
    let mark = format!(
        r##"<defs><mask id="ring"><rect width="18" height="18" fill="#fff"/><circle cx="{DOT_CX_PT}" cy="{DOT_CY_PT}" r="{RING_RADIUS_PT}" fill="#000"/></mask></defs><g mask="url(#ring)">"##
    );
    let dot = format!(
        r##"</g><circle cx="{DOT_CX_PT}" cy="{DOT_CY_PT}" r="{DOT_RADIUS_PT}" fill="#000"/></svg>"##
    );
    let Some(open_end) = GLYPH_SVG.find('>').map(|at| at + 1) else {
        return GLYPH_SVG.to_owned();
    };
    let body = GLYPH_SVG[open_end..].trim_end().trim_end_matches("</svg>");
    format!("{}{mark}{body}{dot}", &GLYPH_SVG[..open_end])
}

/// `svg` drawn `px` square, straight RGBA; none when it can't be drawn.
fn render(svg: &str, px: u32) -> Option<Vec<u8>> {
    rune::image::svg_rgba_cover(svg.as_bytes(), px)
        .inspect_err(|error| log::warn!("the menu bar icon was not drawn: {error}"))
        .ok()
}

#[cfg(test)]
mod tests {
    //! The glyph's pixels and the words beside it.

    use super::*;

    /// The alpha of pixel (`x`, `y`) in an image `side` pixels square.
    fn alpha(pixels: &[u8], side: u32, x: u32, y: u32) -> u8 {
        pixels[((y * side + x) * 4 + 3) as usize]
    }

    #[test]
    fn the_glyph_is_one_colour_with_the_gamepad_cut_out() {
        let pixels = render(&glyph_svg(false), 36).unwrap();
        assert!(
            pixels.chunks(4).all(|p| p[..3] == [0, 0, 0] || p[3] == 0),
            "only black, so macOS can tint it"
        );
        // The bubble's body is solid; the d-pad's centre and a button are holes.
        assert_eq!(alpha(&pixels, 36, 6, 22), 255);
        assert_eq!(alpha(&pixels, 36, 12, 15), 0);
        assert_eq!(alpha(&pixels, 36, 24, 12), 0);
    }

    #[test]
    fn a_dot_sits_in_a_clear_ring_on_the_top_right_corner() {
        let plain = render(&glyph_svg(false), 36).unwrap();
        let dotted = render(&glyph_svg(true), 36).unwrap();
        // The dot's centre is ink; between it and the bubble, the ring is clear.
        assert_eq!(alpha(&dotted, 36, 31, 5), 255);
        assert_eq!(alpha(&dotted, 36, 27, 7), 0);
        assert_ne!(alpha(&plain, 36, 27, 7), 0, "the ring cuts into the bubble");
        // Away from the corner the glyph is unchanged.
        assert_eq!(alpha(&plain, 36, 6, 22), alpha(&dotted, 36, 6, 22));
    }

    #[test]
    fn a_count_goes_beside_the_icon_and_nothing_else_does() {
        assert_eq!(title(&Mark::Count("99+".to_owned())), "99+");
        assert_eq!(title(&Mark::Dot), "");
        assert_eq!(title(&Mark::Nothing), "");
        assert!(icon(&Mark::Dot).is_some());
    }
}
