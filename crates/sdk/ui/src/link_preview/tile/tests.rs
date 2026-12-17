//! Which cards become a portrait tile, and the tile's box, from embeds shaped as the server
//! sends them.

use super::*;
use crate::link_preview::{LinkPreview, preview};
use papo_sdk::{Embed, EmbedMedia, EmbedPicture, Uuid};

fn picture(width: Option<i64>, height: Option<i64>) -> EmbedMedia {
    EmbedMedia {
        mime_type: Some("image/webp".into()),
        width,
        height,
        ..Default::default()
    }
}

fn page(thumbnail: EmbedMedia) -> Embed {
    Embed {
        id: Some(Uuid::from_u128(7).to_string()),
        source_type: Some("link".into()),
        fetch_method: Some("opengraph".into()),
        url: Some("https://site.example/reel/1".into()),
        title: Some("A reel".into()),
        thumbnail: Some(thumbnail),
        ..Default::default()
    }
}

fn card(embed: &Embed) -> LinkCard {
    match preview(embed) {
        Some(LinkPreview::Card(card)) => *card,
        _ => panic!("a card was expected"),
    }
}

const BOUNDS: MediaBounds = MediaBounds {
    max_width_pt: 448.0,
    max_height_pt: 336.0,
};

#[test]
fn a_picture_three_by_four_or_taller_is_a_tile_and_a_wider_one_is_not() {
    assert_eq!(
        card(&page(picture(Some(300), Some(400)))).tile_media(),
        Some((300, 400))
    );
    assert_eq!(
        card(&page(picture(Some(1080), Some(1920)))).tile_media(),
        Some((1080, 1920))
    );
    // 4 : 5 stays under the text (Christian, 2026-12-17).
    assert_eq!(
        card(&page(picture(Some(800), Some(1000)))).tile_media(),
        None
    );
    assert_eq!(
        card(&page(picture(Some(1000), Some(1000)))).tile_media(),
        None
    );
    assert_eq!(
        card(&page(picture(Some(1600), Some(900)))).tile_media(),
        None
    );
}

#[test]
fn a_picture_without_a_size_keeps_todays_layout() {
    assert_eq!(card(&page(picture(None, None))).tile_media(), None);
    assert_eq!(card(&page(picture(Some(300), None))).tile_media(), None);
}

#[test]
fn a_provider_player_keeps_todays_layout() {
    let mut embed = page(picture(Some(720), Some(1280)));
    embed.video = Some(EmbedMedia {
        url: Some("https://www.youtube.com/embed/dQw4w9WgXcQ".into()),
        ..Default::default()
    });
    assert_eq!(card(&embed).tile_media(), None);
}

#[test]
fn a_tall_relayed_clip_is_a_tile_by_its_own_size_else_its_posters() {
    let mut embed = page(picture(Some(1600), Some(900)));
    embed.video = Some(EmbedMedia {
        mime_type: Some("video/mp4".into()),
        width: Some(720),
        height: Some(1280),
        ..Default::default()
    });
    assert_eq!(card(&embed).tile_media(), Some((720, 1280)));

    embed.thumbnail = Some(picture(Some(720), Some(1280)));
    embed.video.as_mut().unwrap().width = None;
    embed.video.as_mut().unwrap().height = None;
    assert_eq!(card(&embed).tile_media(), Some((720, 1280)));
}

#[test]
fn two_pictures_stay_an_album() {
    let mut embed = page(picture(Some(300), Some(600)));
    embed.url = Some("https://x.com/demo/status/1".into());
    let item = |n: u128| EmbedPicture {
        id: Uuid::from_u128(n).to_string(),
        mime_type: "image/webp".into(),
        width: Some(300),
        height: Some(600),
        alt_text: None,
    };
    embed.pictures = Some(vec![item(1)]);
    assert!(card(&embed).tile_media().is_some());
    embed.pictures = Some(vec![item(1), item(2)]);
    assert_eq!(card(&embed).tile_media(), None);
}

#[test]
fn the_tile_follows_the_pictures_shape_up_to_nine_by_sixteen() {
    let card_3x4 = card(&page(picture(Some(300), Some(400))));
    let tile = card_3x4.tile_box(135.0, BOUNDS).unwrap();
    assert_eq!((tile.width_pt, tile.height_pt), (135.0, 180.0));
    assert_eq!(tile.fit, MediaFit::Fill);

    // Taller than 9 : 16 is cropped to it: 135 wide is 240 tall.
    let tall = card(&page(picture(Some(300), Some(1000))));
    let tile = tall.tile_box(135.0, BOUNDS).unwrap();
    assert_eq!((tile.width_pt, tile.height_pt), (135.0, 240.0));
}

#[test]
fn the_tile_never_passes_its_hosts_height() {
    let tall = card(&page(picture(Some(1080), Some(1920))));
    let short_window = MediaBounds {
        max_width_pt: 600.0,
        max_height_pt: 220.0,
    };
    let tile = tall.tile_box(201.0, short_window).unwrap();
    assert_eq!((tile.width_pt, tile.height_pt), (201.0, 220.0));
}

#[test]
fn a_column_under_120_stacks_the_card() {
    assert!(tile_beside(265.0, 135.0, 10.0));
    assert!(!tile_beside(264.0, 135.0, 10.0));
}

#[test]
fn whole_lines_fit_beside_the_tile_up_to_eight() {
    assert_eq!(tile_body_lines(130.0, 20.0), 6);
    assert_eq!(tile_body_lines(400.0, 20.0), 8);
    assert_eq!(tile_body_lines(-4.0, 20.0), 0);
    assert_eq!(tile_body_lines(f32::NAN, 20.0), 0);
}

#[test]
fn a_posts_one_gallery_picture_decides_the_tile_not_its_thumbnail() {
    let mut embed = page(picture(Some(720), Some(1280)));
    embed.url = Some("https://x.com/demo/status/1".into());
    embed.pictures = Some(vec![EmbedPicture {
        id: Uuid::from_u128(3).to_string(),
        mime_type: "image/webp".into(),
        width: Some(1600),
        height: Some(900),
        alt_text: None,
    }]);
    assert_eq!(
        card(&embed).tile_media(),
        None,
        "the gallery picture is wide"
    );
}

#[test]
fn beside_a_tile_a_quote_or_fields_are_more_to_read() {
    let mut embed = page(picture(Some(300), Some(400)));
    embed.description = Some("Short.".into());
    let plain = card(&embed);
    assert!(!plain.can_preview_with_tile(false));
    assert!(plain.can_preview_with_tile(true));
    embed.fields = Some(vec![papo_sdk::EmbedField {
        name: Some("Bird".into()),
        value: Some("European".into()),
        ..Default::default()
    }]);
    assert!(card(&embed).can_preview_with_tile(false));
}
