//! Windows places the global menus in the draggable caption. Rune owns the
//! three system buttons and the non-client hit tests for resizing and Snap.

use rune::{Color, Cx, El, PopupItem, PopupMenu, Tx, row, text};

use super::{Menu, SPECS, Shell, menu_name, pick};

pub(crate) fn titlebar(cx: &Cx<Shell>) -> Option<El> {
    let chrome = cx.chrome_insets();
    if chrome.height <= 0.0 {
        return None;
    }
    let (paper, ink) = if cx.system_dark() {
        (Color::BLACK, Color::WHITE)
    } else {
        (Color::WHITE, Color::BLACK)
    };
    let compact = cx.window_size().0 - chrome.leading - chrome.trailing < 340.0;
    let mut bar = row()
        .key("windows-titlebar")
        .w_full()
        .h(chrome.height)
        .window_drag()
        .fill(paper)
        .items_center();
    for (id, section) in [
        ("app", Menu::App),
        ("go", Menu::Go),
        ("message", Menu::Message),
        ("window", Menu::Window),
    ] {
        let name = menu_name(section)?;
        let anchor = format!("caption-{id}");
        bar = bar.child(
            row()
                .key(anchor.clone())
                .h(chrome.height)
                .px(12.0)
                .items_center()
                .hover_fill(ink.alpha(0.08))
                .role("button")
                .on_press(move |_: &mut Shell, tx: &mut Tx| {
                    let mut choices = PopupMenu::new();
                    for spec in &SPECS {
                        if compact || spec.menu == section {
                            let mut choice = PopupItem::new(spec.id, (spec.title)());
                            if let Ok(keys) = spec.keys().parse() {
                                choice = choice.key_equivalent(keys);
                            }
                            choices = choices.item(choice);
                        }
                    }
                    tx.popup_menu(choices, anchor.clone(), |shell: &mut Shell, chosen, tx| {
                        if let Some(id) = chosen {
                            pick(shell, id, tx);
                        }
                    });
                })
                .child(text(name).color(ink.alpha(0.82))),
        );
        if compact {
            break;
        }
    }
    Some(bar)
}
