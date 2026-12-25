//! Colour arithmetic for Papo's look: linear sRGB made from and taken apart into `OKLCH`, WCAG
//! contrast, and the mixes the tokens are built with. Which colours there are is `palette`'s.

/// A colour in linear sRGB, each channel 0–1.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Colour {
    red: f32,
    green: f32,
    blue: f32,
}

/// `OKLCH`: lightness 0–1, chroma from 0, hue in degrees.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Lch {
    pub(super) lightness: f32,
    pub(super) chroma: f32,
    pub(super) hue_degrees: f32,
}

/// How much chroma is given up per step while a colour is brought into sRGB.
const GAMUT_CHROMA_STEP: f32 = 0.001;
/// How far a colour may come back from sRGB and still count as shown unchanged.
const GAMUT_TOLERANCE: f32 = 1e-3;

impl Lch {
    pub(super) const fn new(lightness: f32, chroma: f32, hue_degrees: f32) -> Self {
        Self {
            lightness,
            chroma,
            hue_degrees,
        }
    }

    /// The colour, cut off per channel where sRGB cannot show it.
    pub(super) fn colour(self) -> Colour {
        let (sin, cos) = self.hue_degrees.to_radians().sin_cos();
        Colour::from_oklab([self.lightness, self.chroma * cos, self.chroma * sin])
    }

    /// The colour with as much of its chroma as sRGB shows at its lightness and hue.
    pub(super) fn fitted(self) -> Colour {
        let mut chroma = self.chroma;
        while chroma > 0.0 {
            let candidate = Self { chroma, ..self };
            if candidate.is_shown() {
                return candidate.colour();
            }
            chroma -= GAMUT_CHROMA_STEP;
        }
        Self {
            chroma: 0.0,
            ..self
        }
        .colour()
    }

    fn is_shown(self) -> bool {
        let [lightness, a, b] = self.colour().to_oklab();
        let (sin, cos) = self.hue_degrees.to_radians().sin_cos();
        (lightness - self.lightness).abs() < GAMUT_TOLERANCE
            && (a - self.chroma * cos).abs() < GAMUT_TOLERANCE
            && (b - self.chroma * sin).abs() < GAMUT_TOLERANCE
    }
}

impl Colour {
    pub(super) const BLACK: Self = Self::linear(0.0);
    pub(super) const WHITE: Self = Self::linear(1.0);

    const fn linear(grey: f32) -> Self {
        Self {
            red: grey,
            green: grey,
            blue: grey,
        }
    }

    /// From 8-bit sRGB channels.
    pub(super) fn from_rgb([red, green, blue]: [u8; 3]) -> Self {
        let decode = |channel: u8| {
            let encoded = f32::from(channel) / 255.0;
            if encoded <= 0.040_45 {
                encoded / 12.92
            } else {
                ((encoded + 0.055) / 1.055).powf(2.4)
            }
        };
        Self {
            red: decode(red),
            green: decode(green),
            blue: decode(blue),
        }
    }

    /// As 8-bit sRGB channels.
    pub(super) fn to_rgb(self) -> [u8; 3] {
        [self.red, self.green, self.blue].map(|channel| {
            let encoded = if channel <= 0.003_130_8 {
                channel * 12.92
            } else {
                1.055 * channel.powf(1.0 / 2.4) - 0.055
            };
            #[expect(
                clippy::cast_possible_truncation,
                clippy::cast_sign_loss,
                reason = "clamped to a byte's range"
            )]
            let byte = (encoded.clamp(0.0, 1.0) * 255.0).round() as u8;
            byte
        })
    }

    fn from_oklab([lightness, a, b]: [f32; 3]) -> Self {
        // Without a hue the three channels are one number; the matrix would round them apart.
        if a == 0.0 && b == 0.0 {
            return Self::linear(lightness.powi(3).clamp(0.0, 1.0));
        }
        let long = (lightness + 0.396_337_78 * a + 0.215_803_76 * b).powi(3);
        let medium = (lightness - 0.105_561_346 * a - 0.063_854_17 * b).powi(3);
        let short = (lightness - 0.089_484_18 * a - 1.291_485_5 * b).powi(3);
        Self {
            red: (4.076_741_7 * long - 3.307_711_6 * medium + 0.230_969_94 * short).clamp(0.0, 1.0),
            green: (-1.268_438 * long + 2.609_757_4 * medium - 0.341_319_38 * short)
                .clamp(0.0, 1.0),
            blue: (-0.004_196_086_3 * long - 0.703_418_6 * medium + 1.707_614_7 * short)
                .clamp(0.0, 1.0),
        }
    }

    fn to_oklab(self) -> [f32; 3] {
        let Self { red, green, blue } = self;
        let long = (0.412_221_47 * red + 0.536_332_55 * green + 0.051_445_995 * blue).cbrt();
        let medium = (0.211_903_5 * red + 0.680_699_5 * green + 0.107_396_96 * blue).cbrt();
        let short = (0.088_302_46 * red + 0.281_718_85 * green + 0.629_978_7 * blue).cbrt();
        [
            0.210_454_26 * long + 0.793_617_8 * medium - 0.004_072_047 * short,
            1.977_998_5 * long - 2.428_592_2 * medium + 0.450_593_7 * short,
            0.025_904_037 * long + 0.782_771_77 * medium - 0.808_675_77 * short,
        ]
    }

    pub(super) fn lch(self) -> Lch {
        let [lightness, a, b] = self.to_oklab();
        // Not `f32::atan2`: glibc 2.43 gave that one a new version, and the iOS check runs a library
        // built on such a system in a container with an older one.
        #[expect(clippy::cast_possible_truncation, reason = "an angle within ±π")]
        let hue = f64::from(b).atan2(f64::from(a)) as f32;
        Lch {
            lightness,
            chroma: a.hypot(b),
            hue_degrees: hue.to_degrees().rem_euclid(360.0),
        }
    }

    /// `share` of the way to `tint` in `OKLab`, so the mix keeps close to this colour's perceived
    /// lightness and the text on it stays readable.
    pub(super) fn mixed(self, tint: Self, share: f32) -> Self {
        let (from, to) = (self.to_oklab(), tint.to_oklab());
        Self::from_oklab([0, 1, 2].map(|at| from[at] + (to[at] - from[at]) * share))
    }

    /// WCAG 2 contrast ratio, 1–21.
    pub(super) fn contrast(self, other: Self) -> f32 {
        let (one, two) = (self.luminance(), other.luminance());
        (one.max(two) + 0.05) / (one.min(two) + 0.05)
    }

    /// Black or white, whichever contrasts more with this colour.
    pub(super) fn text_on(self) -> Self {
        if self.contrast(Self::BLACK) >= self.contrast(Self::WHITE) {
            Self::BLACK
        } else {
            Self::WHITE
        }
    }

    fn luminance(self) -> f32 {
        0.2126 * self.red + 0.7152 * self.green + 0.0722 * self.blue
    }
}
