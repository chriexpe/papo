//! The phone's colours against the desktop's, and their contrast floors at every setting.

use super::background::{Accent, Background, BackgroundColour, HighlightHues};
use super::colour::Colour;
use super::palette::{LookChoice, PhoneLook, PhonePalette, Rgb, accent_swatch};
use super::presets::BackgroundPreset;
use super::theme::Theme;

fn choice(theme: Theme) -> LookChoice {
    LookChoice {
        theme,
        accent: Accent::default(),
        background: Background::default(),
        highlight_hues: HighlightHues::default(),
    }
}

/// Every theme and accent, with every 15° of background and highlight hue, at three strengths
/// and with a second colour.
fn every_choice() -> impl Iterator<Item = LookChoice> {
    Theme::ALL.into_iter().flat_map(|theme| {
        Accent::ALL.into_iter().flat_map(move |accent| {
            (0..360_u16).step_by(15).flat_map(move |hue| {
                [0.0, 0.5, 1.0].into_iter().map(move |vividness| {
                    let hue_degrees = f32::from(hue);
                    let colours = [
                        BackgroundColour {
                            hue_degrees,
                            vividness,
                        },
                        BackgroundColour {
                            hue_degrees: hue_degrees + 180.0,
                            vividness: 1.0,
                        },
                    ];
                    LookChoice {
                        theme,
                        accent,
                        background: Background::new(&colours, 1.0),
                        highlight_hues: HighlightHues {
                            mention_degrees: hue_degrees,
                            everyone_degrees: hue_degrees + 120.0,
                            reply_degrees: hue_degrees + 240.0,
                        },
                    }
                })
            })
        })
    })
}

/// The contrast as drawn, of the rounded colours.
fn contrast(one: Rgb, two: Rgb) -> f32 {
    Colour::from_rgb(one).contrast(Colour::from_rgb(two))
}

/// Every surface that text sits on, by name.
fn surfaces(palette: &PhonePalette) -> Vec<(&'static str, Rgb)> {
    let mut surfaces = vec![
        ("content", palette.content),
        ("row", palette.row),
        ("tile", palette.tile),
        ("selected", palette.selected),
        ("mention", palette.highlight_mention),
        ("everyone", palette.highlight_everyone),
        ("reply", palette.highlight_reply),
    ];
    surfaces.extend(palette.sidebar.iter().map(|stop| ("sidebar", *stop)));
    surfaces
}

/// What rounding a colour to bytes may take off its contrast.
const ROUNDING: f32 = 0.05;

#[test]
fn muted_text_and_links_read_on_every_surface_at_every_setting() {
    for choice in every_choice() {
        let look = PhoneLook::new(&choice);
        for (name, surface) in surfaces(look.palette()) {
            for (ink, colour) in [
                ("muted", look.palette().muted),
                ("link", look.palette().link),
            ] {
                let ratio = contrast(colour, surface);
                assert!(
                    ratio >= 4.5 - ROUNDING,
                    "{ink} on {name}: {ratio:.2}:1 with {choice:?}"
                );
            }
        }
    }
}

#[test]
fn text_reads_on_what_the_accent_and_the_link_fill() {
    for choice in every_choice() {
        let look = PhoneLook::new(&choice);
        let palette = look.palette();
        for (text, fill) in [
            (palette.on_link, palette.link),
            ([255; 3], palette.accent_fill),
        ] {
            let ratio = contrast(text, fill);
            assert!(ratio >= 4.5 - ROUNDING, "{ratio:.2}:1 with {choice:?}");
        }
    }
}

#[test]
fn a_line_of_feedback_reads_where_it_stands() {
    for choice in every_choice() {
        let look = PhoneLook::new(&choice);
        let palette = look.palette();
        for colour in [
            palette.danger_text,
            palette.warning_text,
            palette.success_text,
        ] {
            let ratio = contrast(colour, palette.content);
            assert!(ratio >= 4.5 - ROUNDING, "{ratio:.2}:1 with {choice:?}");
        }
    }
}

#[test]
fn a_block_and_a_chosen_row_show_against_their_screens() {
    for choice in every_choice() {
        let look = PhoneLook::new(&choice);
        let palette = look.palette();
        let sidebar = palette.sidebar[0];
        for (name, block, screen) in [
            ("tile on content", palette.tile, palette.content),
            ("tile on sidebar", palette.tile, sidebar),
            ("selected on sidebar", palette.selected, sidebar),
        ] {
            let ratio = contrast(block, screen);
            assert!(ratio >= 1.05, "{name}: {ratio:.3}:1 with {choice:?}");
        }
    }
}

#[test]
fn a_name_reads_and_keeps_its_hue_in_any_role_colour() {
    for theme in Theme::ALL {
        let look = PhoneLook::new(&choice(theme));
        for role in [
            [0x61, 0xCB, 0x7C],
            [0x20, 0x20, 0xA0],
            [0xFF, 0xFF, 0x00],
            [0; 3],
            [255; 3],
        ] {
            let name = look.name(role);
            let mark = look.mark(role);
            for (at, surface) in surfaces(look.palette()) {
                assert!(
                    contrast(name, surface) >= 4.5 - ROUNDING,
                    "{theme:?} {role:?} on {at}"
                );
                assert!(
                    contrast(mark, surface) >= 3.0 - ROUNDING,
                    "{theme:?} {role:?} on {at}"
                );
            }
            let (from, to) = (Colour::from_rgb(role).lch(), Colour::from_rgb(name).lch());
            if from.chroma > 0.05 && to.chroma > 0.05 {
                let apart = (from.hue_degrees - to.hue_degrees).abs();
                assert!(
                    apart.min(360.0 - apart) < 6.0,
                    "{theme:?} {role:?} became {name:?}"
                );
            }
        }
    }
}

#[test]
fn a_role_colour_that_already_reads_stays_as_it_is() {
    let look = PhoneLook::new(&choice(Theme::Graphite));
    let green = [0x61, 0xCB, 0x7C];
    assert_eq!(look.name(green), green);
}

#[test]
fn oled_stays_true_black_and_without_a_background_colour_the_surfaces_are_grey() {
    for choice in every_choice().filter(|choice| choice.theme == Theme::Oled) {
        let look = PhoneLook::new(&choice);
        assert_eq!(look.palette().content, [0; 3]);
        assert!(look.palette().sidebar.iter().all(|stop| *stop == [0; 3]));
    }
    for theme in Theme::ALL {
        let plain = LookChoice {
            background: BackgroundPreset::Neutral.background(),
            ..choice(theme)
        };
        let look = PhoneLook::new(&plain);
        for [red, green, blue] in [look.palette().row, look.palette().tile] {
            assert!(red == green && green == blue, "{theme:?}");
        }
        assert_eq!(look.palette().sidebar.len(), 1, "{theme:?}");
    }
}

#[test]
fn further_background_colours_change_only_the_screens_that_list_conversations() {
    let two = LookChoice {
        background: BackgroundPreset::Dusk.background(),
        ..choice(Theme::Graphite)
    };
    let first = LookChoice {
        background: Background::new(&two.background.colours()[..1], two.background.strength()),
        ..two.clone()
    };
    let (two, first) = (PhoneLook::new(&two), PhoneLook::new(&first));
    assert_eq!(two.palette().sidebar.len(), 2);
    assert_eq!(two.palette().sidebar[0], first.palette().sidebar[0]);
    assert_eq!(two.palette().content, first.palette().content);
}

#[test]
fn a_background_holds_its_values_to_their_ranges() {
    let wild = BackgroundColour {
        hue_degrees: -90.0,
        vividness: 7.0,
    };
    let broken = BackgroundColour {
        hue_degrees: f32::NAN,
        vividness: f32::INFINITY,
    };
    let background = Background::new(&[wild, broken, wild, wild], f32::NAN);
    assert_eq!(background.colours().len(), 3);
    let kept = background.colours()[0];
    assert!((kept.hue_degrees - 270.0).abs() < 1e-3 && (kept.vividness - 1.0).abs() < 1e-6);
    let read = background.colours()[1];
    assert!(read.hue_degrees.abs() < 1e-6 && read.vividness.abs() < 1e-6);
    assert!(background.strength().abs() < 1e-6);
}

#[test]
fn every_preset_is_recognised_as_itself() {
    for preset in BackgroundPreset::ALL {
        assert_eq!(
            BackgroundPreset::matching(&preset.background()),
            Some(preset)
        );
    }
    let ink = BackgroundPreset::Ink.background();
    assert_eq!(ink, Background::default());
    let stronger = Background::new(ink.colours(), 0.6);
    assert_eq!(BackgroundPreset::matching(&stronger), None);
}

#[test]
fn harmony_keeps_the_first_colour_and_goes_through_its_arrangements() {
    let ink = BackgroundPreset::Ink.background();
    let counts: Vec<usize> = (0..5)
        .map(|step| ink.in_harmony(step).colours().len())
        .collect();
    assert_eq!(counts, [2, 3, 3, 3, 2]);
    let opposite = ink.in_harmony(0);
    assert_eq!(opposite.colours()[0], ink.colours()[0]);
    assert!((opposite.colours()[1].hue_degrees - 75.0).abs() < 1e-3);
    let neutral = BackgroundPreset::Neutral.background();
    assert_eq!(neutral.in_harmony(0), neutral);
}

#[test]
fn an_accent_is_shown_as_the_desktop_draws_it() {
    assert_near(accent_swatch(Accent::Blue, Theme::Graphite), "499EFF");
    assert_near(accent_swatch(Accent::Blue, Theme::Light), "1270D9");
}

/// Both sides round to bytes, and each platform's maths library rounds in its own way before.
fn assert_near(colour: Rgb, hex: &str) {
    let expected = [0, 2, 4].map(|at| u8::from_str_radix(&hex[at..at + 2], 16).unwrap());
    let near = colour
        .iter()
        .zip(expected)
        .all(|(one, two)| one.abs_diff(two) <= 2);
    assert!(near, "{colour:02X?} is not {hex}");
}

#[test]
fn the_desktops_colours_are_the_phones() {
    for line in include_str!("desktop_look.txt")
        .lines()
        .filter(|line| !line.starts_with('#'))
    {
        let parts: Vec<Vec<&str>> = line
            .split('|')
            .map(|part| part.split_whitespace().collect())
            .collect();
        let [chosen, sidebar, others] = parts.as_slice() else {
            panic!("three parts: {line}");
        };
        let look = PhoneLook::new(&chosen_in(chosen));
        let palette = look.palette();
        assert_eq!(palette.sidebar.len(), sidebar.len(), "{line}");
        for (stop, hex) in palette.sidebar.iter().zip(sidebar) {
            assert_near(*stop, hex);
        }
        let ours = [
            palette.content,
            palette.row,
            palette.selected,
            palette.highlight_mention,
            palette.highlight_reply,
            palette.link,
            palette.danger_text,
            palette.warning_text,
            palette.success_text,
            palette.available,
            palette.away,
            palette.busy,
        ];
        assert_eq!(ours.len(), others.len(), "{line}");
        for (colour, hex) in ours.into_iter().zip(others) {
            assert_near(colour, hex);
        }
    }
}

fn chosen_in(words: &[&str]) -> LookChoice {
    let [theme, accent, strength, colours, mention, reply] = words else {
        panic!("six words: {words:?}");
    };
    let named = |wanted: &str, name: String| wanted == name;
    let colours: Vec<BackgroundColour> = colours
        .split(',')
        .map(|colour| {
            let (hue, vividness) = colour.split_once(':').unwrap();
            BackgroundColour {
                hue_degrees: hue.parse().unwrap(),
                vividness: vividness.parse().unwrap(),
            }
        })
        .collect();
    LookChoice {
        theme: Theme::ALL
            .into_iter()
            .find(|candidate| named(theme, format!("{candidate:?}")))
            .unwrap(),
        accent: Accent::ALL
            .into_iter()
            .find(|candidate| named(accent, format!("{candidate:?}")))
            .unwrap(),
        background: Background::new(&colours, strength.parse().unwrap()),
        highlight_hues: HighlightHues {
            mention_degrees: mention.parse().unwrap(),
            reply_degrees: reply.parse().unwrap(),
            ..HighlightHues::default()
        },
    }
}
