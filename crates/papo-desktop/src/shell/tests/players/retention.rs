//! Native page commands recorded by the headless shell as distinct provider cards are visited.
use super::{calls, with_youtube};
use crate::link_cards::player::PlayerEvent;
use crate::message_media::received::{MediaAt, MediaSurface};
use crate::provider_players::{Phase, PlayerKey};
use crate::shell::Shell;
use crate::web_view::{PageEvent, WebEvent};
use papo_sdk::Uuid;
use papo_sdk_ui::{PlayerProvider, TimelineItem};
use rune::Tx;
use std::sync::Arc;

#[test]
fn changing_channel_or_server_stops_the_page_before_the_next_frame() {
    use crate::shell::tests::navigation::ana;
    use crate::timeline::TimelineKey;

    let mut rt = with_youtube();
    let key = super::player_key(&rt);
    let original = rt.state.tabs.shown().unwrap().key;
    let other_channel = TimelineKey {
        channel: Uuid::from_u128(2),
        ..original
    };
    let other_server = TimelineKey {
        account: ana("another").id,
        ..original
    };
    for destination in [Some(other_channel), Some(other_server), None] {
        super::play_once(&mut rt);
        let page = rt.state.players.store.page(key).unwrap();
        rt.update(move |shell, tx| {
            if destination.is_some() {
                shell.web_event(WebEvent::Page(page, PageEvent::Painted), tx);
                shell.web_event(WebEvent::Page(page, PageEvent::Sound(true)), tx);
            }
            assert!(shell.switch_timeline(Some(original)).is_none());
            assert_eq!(shell.players.store.page(key), Some(page));
            assert!(shell.switch_timeline(destination).is_some());
            assert_eq!(shell.players.store.phase(key), Some(Phase::Stopped));
            assert!(!shell.players.sources.contains_key(&page));
            assert!(!shell.web_event(WebEvent::Page(page, PageEvent::Painted), tx));
            shell.switch_timeline(Some(original));
        });
        assert_eq!(
            calls()
                .iter()
                .filter(|call| **call == format!("close {page}"))
                .count(),
            1
        );
        assert_eq!(rt.state.players.store.page(key), None);
    }
}

#[test]
fn panels_over_the_same_conversation_keep_the_page_past_the_scroll_grace_period() {
    use crate::picker::OpenPicker;

    for shortcut in [',', 'f', 'p', 'g', 'e'] {
        let mut rt = with_youtube();
        let key = super::player_key(&rt);
        super::play_once(&mut rt);
        let page = rt.state.players.store.page(key).unwrap();
        rt.update(move |shell, tx| {
            shell.gif.keyed = false;
            shell.web_event(WebEvent::Page(page, PageEvent::Painted), tx);
            shell.web_event(WebEvent::Page(page, PageEvent::Sound(true)), tx);
        });
        rt.key(crate::key_chords::press::primary(shortcut));
        super::settle(&mut rt);
        match shortcut {
            ',' => assert!(rt.state.settings().is_some()),
            'f' => assert!(rt.state.search.is_some()),
            'p' => assert!(rt.state.shown_pins_panel().is_some()),
            'g' => assert!(matches!(rt.state.picker, Some(OpenPicker::Gif(_)))),
            'e' => assert!(matches!(rt.state.picker, Some(OpenPicker::Emoji(_)))),
            _ => unreachable!(),
        }
        rt.update(|shell, tx| {
            shell.want_media();
            shell.poll_players(100.0, tx);
            shell.poll_players(111.0, tx);
        });
        assert_eq!(rt.state.players.store.page(key), Some(page), "{shortcut}");
        assert!(!calls().iter().any(|call| call.starts_with("close ")));
    }
}

#[test]
fn evicting_the_last_card_drops_the_page_origin() {
    visit(4);
}

#[test]
#[ignore = "component workload for provider source retention"]
fn unique_cards_release_their_page_origins() {
    for visited in [32, 2048] {
        visit(visited);
    }
}

fn visit(visited: usize) {
    let mut rt = with_youtube();
    rt.update(move |shell, tx| {
        exercise(shell, tx, visited);
    });
    let mut pages = std::collections::HashSet::new();
    let mut peak_pages = 0;
    let mut opened = 0;
    for call in calls() {
        let mut fields = call.split_whitespace();
        match fields.next() {
            Some("open") => {
                assert!(pages.insert(fields.next().unwrap().to_owned()));
                opened += 1;
                peak_pages = peak_pages.max(pages.len());
            }
            Some("close") => {
                assert!(pages.remove(fields.next().unwrap()));
            }
            _ => {}
        }
    }
    assert_eq!(opened, visited);
    assert_eq!(peak_pages, crate::provider_players::MAX_LIVE);
    assert!(pages.is_empty());
    #[expect(clippy::print_stderr, reason = "component benchmark")]
    {
        eprintln!("visited={visited} peak_open_page_commands={peak_pages}");
    }
}

fn exercise(shell: &mut Shell, tx: &mut Tx, visited: usize) {
    shell.players.settings.allow(PlayerProvider::YouTube);
    let open = shell.tabs.shown().unwrap();
    let (base, content) = open.message(super::message_id(3)).unwrap();
    let (base, content) = ((**base).clone(), Arc::clone(content));
    let mut at = MediaAt {
        account: open.key.account,
        channel: open.key.channel,
        message: Uuid::nil(),
        surface: MediaSurface::Timeline,
        index: 0,
    };
    for index in 0..visited {
        let mut message = base.clone();
        let id = Uuid::from_u128(50_000 + index as u128);
        message.id = Some(id.to_string());
        shell.tabs.shown_mut().unwrap().items.set(
            2,
            Arc::new(TimelineItem::Message {
                id,
                message: Arc::new(message),
                content: Arc::clone(&content),
                reply: None,
                pending: None,
            }),
        );
        at.message = id;
        let key = PlayerKey {
            account: at.account,
            channel: at.channel,
            message: id,
            embed: super::embed_id(),
        };
        shell.player_event(at, key, PlayerEvent::Play, tx);
        assert!(shell.players.store.page(key).is_some());
        assert!(shell.players.store.live_pages().len() <= crate::provider_players::MAX_LIVE);
    }
    // Local row eviction must not dispose of either admitted native page.
    shell.tabs.shown_mut().unwrap().items.remove(2);
    shell.players_drawn(&std::collections::HashSet::new());
    let pages = shell.players.store.live_pages().len();
    assert_eq!(pages, crate::provider_players::MAX_LIVE);
    let origins = shell.players.sources.len();
    let bytes = origins * size_of::<MediaAt>();
    let commands = shell.players.store.release_all();
    shell.run_player_commands(commands);
    shell.players_drawn(&std::collections::HashSet::new());
    assert_eq!(origins, pages);
    assert!(shell.players.sources.is_empty());
    assert_eq!(shell.players.store.live_pages(), []);
    #[expect(clippy::print_stderr, reason = "component benchmark")]
    {
        eprintln!(
            "visited={visited} live={pages} origins={origins} origin_payload_bytes={bytes} after_release=0"
        );
    }
}

#[test]
fn pressing_the_same_live_card_after_an_attachment_insert_updates_its_controls() {
    let mut rt = with_youtube();
    let key = super::player_key(&rt);
    super::play_once(&mut rt);
    let page = rt.state.players.store.page(key).unwrap();
    let at = rt.state.players.sources[&page].at;
    rt.update(move |shell, tx| {
        let open = shell.tabs.shown_mut().unwrap();
        let (message, content) = open.message(key.message).unwrap();
        let mut message = (**message).clone();
        message.attachments = Some(vec![papo_sdk::Attachment::default()]);
        let replacement = TimelineItem::Message {
            id: key.message,
            message: Arc::new(message),
            content: Arc::clone(content),
            reply: None,
            pending: None,
        };
        open.items.set(2, Arc::new(replacement));
        shell.play_player(MediaAt { index: 1, ..at }, tx);
    });
    assert_eq!(rt.state.players.store.page(key), Some(page));
    assert_eq!(rt.state.players.sources[&page].at.index, 1);
    assert_eq!(super::opened().len(), 1);
}
