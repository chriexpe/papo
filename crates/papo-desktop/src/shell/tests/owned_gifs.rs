//! Any GIF takes a star (`docs/design.md` §16.4), headless: an uploaded `.gif` and a KLIPY link
//! the server made a `gif` embed show the star, and starring them keeps the account's own copy
//! while a GIPHY link beside them keeps GIPHY's ID; S stars a message's first GIF and its menu
//! says so, and before the SDK says whether its copy is kept S waits and the menu offers none;
//! the picker without a GIPHY key still shows the own copies among Favorites. The SDK's side,
//! against a test server, is `copies`.

use std::sync::Arc;

use papo_sdk::{Attachment, Message, OwnedGif, OwnedGifSource, Uuid};
use papo_sdk_ui::TimelineItem;
use rune::{Key, Runtime};

use super::replying::{conversation, message_id};
use super::{FRAME_S, Shell, press};
use crate::favorite_gifs::{FavoriteKey, LibraryFavorites, SourceKey};
use crate::gif_picker::{GifPicker, PickedGif};
use crate::menu::Entry;
use crate::message_media::received::{MediaAt, MediaHost, MediaSurface, media_element_key};
use crate::picker::{OpenPicker, PICKER_KEY};
use crate::timeline::rows::message_key;

mod copies;

/// Message 3's uploaded GIF.
const ATTACHMENT: u128 = 0xa77a;
/// Message 3's KLIPY link's embed, and its relayed picture's revision.
const KLIPY_EMBED: u128 = 0x4b1b;
const REVISION: &str = "2026-12-16T10:00:00Z";
/// Message 3's GIPHY link's embed.
const GIPHY_EMBED: u128 = 0x61f1;

/// Message 3 holds an uploaded `.gif`, then a KLIPY link and a GIPHY link, each a `gif` embed.
fn with_any_gifs(rt: &mut Runtime<Shell>) {
    rt.update(|shell, _tx| {
        let open = shell.tabs.shown_mut().unwrap();
        let at = open
            .items
            .iter()
            .position(|item| matches!(item.as_ref(), TimelineItem::Message { id, .. } if *id == message_id(3)))
            .unwrap();
        let TimelineItem::Message {
            id,
            message,
            content,
            reply,
            pending,
        } = open.items[at].as_ref().clone()
        else {
            unreachable!()
        };
        let embeds = serde_json::json!([
            {
                "id": Uuid::from_u128(KLIPY_EMBED).to_string(),
                "fetch_method": "gif",
                "url": "https://klipy.com/gifs/dancing-cat",
                "title": "Dancing cat",
                "image": { "mime_type": "image/gif", "width": 200, "height": 150 },
                "fetched_at": REVISION,
            },
            {
                "id": Uuid::from_u128(GIPHY_EMBED).to_string(),
                "fetch_method": "gif",
                "url": "https://giphy.com/gifs/ReocLd5xHpvanCOQ7Y",
                "title": "Football",
                "thumbnail": { "mime_type": "image/gif", "width": 200, "height": 150 },
            },
        ]);
        let message = Message {
            content: Some(
                "https://klipy.com/gifs/dancing-cat https://media1.giphy.com/media/ReocLd5xHpvanCOQ7Y/giphy.gif"
                    .to_owned(),
            ),
            attachments: Some(vec![Attachment {
                id: Some(Uuid::from_u128(ATTACHMENT).to_string()),
                mime_type: Some("image/gif".to_owned()),
                original_file_name: Some("wave.gif".to_owned()),
                size_bytes: Some(35),
                width: Some(120),
                height: Some(90),
                ..Attachment::default()
            }]),
            embeds: Some(serde_json::from_value(embeds).unwrap()),
            ..Message::clone(&message)
        };
        open.items.set(
            at,
            Arc::new(TimelineItem::Message {
                id,
                message: Arc::new(message),
                content,
                reply,
                pending,
            }),
        );
    });
    rt.frame(FRAME_S);
}

/// The SDK says the account keeps no copy of message 3's GIFs: their stars are known.
fn none_kept(rt: &mut Runtime<Shell>) {
    let account = rt.state.tabs.shown().unwrap().key.account;
    rt.update(move |shell, tx| {
        let sources = [uploaded(), klipy()].map(|key| match key {
            FavoriteKey::Source(source) => source,
            _ => unreachable!(),
        });
        for source in &sources {
            shell.favorite_gifs_mut(account).asking(source.clone());
        }
        let answers = sources.into_iter().map(|source| (source, None)).collect();
        shell.saved_copies_read(account, answers, tx);
    });
    rt.frame(FRAME_S);
}

/// Message 3's picture `index` (its attachment, then its previews) in the conversation.
fn picture(rt: &Runtime<Shell>, index: usize) -> MediaAt {
    let key = rt.state.tabs.shown().unwrap().key;
    MediaAt {
        surface: MediaSurface::Timeline,
        account: key.account,
        channel: key.channel,
        message: message_id(3),
        index,
    }
}

fn menu_labels(rt: &Runtime<Shell>) -> Vec<String> {
    rt.state
        .nav
        .menu
        .iter()
        .flat_map(|menu| menu.entries.iter())
        .filter_map(|entry| match entry {
            Entry::Item(item) => Some(item.label.clone()),
            _ => None,
        })
        .collect()
}

fn shows(rt: &Runtime<Shell>, key: &FavoriteKey) -> bool {
    let account = rt.state.tabs.shown().unwrap().key.account;
    rt.state.favorite_gifs(account).contains(key)
}

fn uploaded() -> FavoriteKey {
    FavoriteKey::Source(SourceKey(OwnedGifSource::Attachment(Uuid::from_u128(
        ATTACHMENT,
    ))))
}

fn klipy() -> FavoriteKey {
    FavoriteKey::Source(SourceKey(OwnedGifSource::EmbedImage {
        embed: Uuid::from_u128(KLIPY_EMBED),
        revision: REVISION.to_owned(),
    }))
}

fn giphy() -> FavoriteKey {
    FavoriteKey::Provider("ReocLd5xHpvanCOQ7Y".to_owned())
}

#[test]
fn an_uploaded_gif_and_a_klipy_gif_show_the_star_and_starring_keeps_an_own_copy() {
    let mut rt = conversation("");
    with_any_gifs(&mut rt);
    none_kept(&mut rt);
    for index in 0..3 {
        let star = format!("{}-star", media_element_key(picture(&rt, index)));
        assert!(rt.find(&star).is_some(), "picture {index} has its star");
    }
    let (upload, klipy_link) = (picture(&rt, 0), picture(&rt, 1));
    rt.update(move |shell, tx| shell.gif_star_pressed(upload, tx));
    rt.update(move |shell, tx| shell.gif_star_pressed(klipy_link, tx));
    rt.frame(FRAME_S);
    assert!(shows(&rt, &uploaded()), "the uploaded GIF is kept");
    assert!(shows(&rt, &klipy()), "the KLIPY GIF is kept");
    assert!(!shows(&rt, &giphy()), "the GIPHY GIF beside them is not");
    rt.update(move |shell, tx| shell.gif_star_pressed(upload, tx));
    assert!(!shows(&rt, &uploaded()), "pressed again: taken out");
}

#[test]
fn a_press_on_an_uploaded_gifs_star_keeps_it() {
    let mut rt = conversation("");
    with_any_gifs(&mut rt);
    none_kept(&mut rt);
    let star = format!("{}-star", media_element_key(picture(&rt, 0)));
    // The rows settle first: the taller message moves the rows while they animate.
    for _ in 0..120 {
        rt.frame(FRAME_S);
    }
    let (x, y) = rt.find(&star).expect("its star");
    rt.pointer_move(x, y);
    rt.frame(FRAME_S);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    rt.frame(FRAME_S);
    assert!(
        shows(&rt, &uploaded()),
        "the star sits over the picture's edge"
    );
}

#[test]
fn s_stars_a_messages_first_gif_its_uploaded_one_and_the_menu_says_so() {
    let mut rt = conversation("");
    with_any_gifs(&mut rt);
    none_kept(&mut rt);
    rt.update(|_shell, tx| tx.focus(message_key(message_id(3)), true));
    rt.frame(FRAME_S);
    press(&mut rt, Key::Text("s".to_owned()));
    assert!(shows(&rt, &uploaded()));
    assert!(!shows(&rt, &klipy()));
    press(&mut rt, Key::Enter);
    let labels = menu_labels(&rt);
    assert!(
        labels.iter().any(|label| label == "Remove from favorites"),
        "{labels:?}"
    );
}

#[test]
fn before_the_sdk_says_whether_a_copy_is_kept_s_waits_for_it_and_the_menu_offers_nothing() {
    let mut rt = conversation("");
    with_any_gifs(&mut rt);
    rt.update(|_shell, tx| tx.focus(message_key(message_id(3)), true));
    rt.frame(FRAME_S);
    press(&mut rt, Key::Text("s".to_owned()));
    assert!(!shows(&rt, &uploaded()), "not yet: which way is unknown");
    press(&mut rt, Key::Enter);
    assert!(
        !menu_labels(&rt)
            .iter()
            .any(|label| label.contains("favorites")),
        "{:?}",
        menu_labels(&rt)
    );
    press(&mut rt, Key::Escape);
    none_kept(&mut rt);
    assert!(shows(&rt, &uploaded()), "the press went with the answer");
}

#[test]
fn a_giphy_link_beside_own_gifs_keeps_giphys_id() {
    let mut rt = conversation("");
    with_any_gifs(&mut rt);
    none_kept(&mut rt);
    let giphy_link = picture(&rt, 2);
    rt.update(move |shell, tx| shell.gif_star_pressed(giphy_link, tx));
    assert!(shows(&rt, &giphy()));
    assert!(!shows(&rt, &uploaded()));
    assert!(!shows(&rt, &klipy()));
}

#[test]
fn without_a_giphy_key_favorites_still_show_own_copies_as_favorites() {
    let mut rt = conversation("");
    let account = rt.state.tabs.shown().unwrap().key.account;
    let copy = OwnedGif {
        id: Uuid::from_u128(9),
        title: "Dancing cat".to_owned(),
        size_bytes: 35,
        width: 200,
        height: 150,
        animated: true,
    };
    rt.update(move |shell, _tx| {
        shell.gif.keyed = false;
        shell.favorites_posted(
            account,
            LibraryFavorites {
                owned: [copy.id].into(),
                ..LibraryFavorites::default()
            },
        );
        let picker = GifPicker::new(false, vec![PickedGif::Owned(copy)], Vec::new());
        shell.picker = Some(OpenPicker::Gif(picker));
    });
    rt.frame(FRAME_S);
    let options: Vec<String> = rt
        .elements()
        .into_iter()
        .filter(|element| element.path.contains(PICKER_KEY) && element.role == "option")
        .filter_map(|element| element.label)
        .collect();
    assert_eq!(options, ["GIF, Dancing cat, favorite"]);
}
