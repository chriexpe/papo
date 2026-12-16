//! The avatar cache's admission, fences and retry rules.

use super::*;
use rune::ImageCache;
use std::sync::Arc;

fn account(n: u128) -> AccountId {
    let server = papo_sdk::ServerAddress::parse("https://lumen.example.invalid")
        .unwrap()
        .id();
    AccountId::new(server, Uuid::from_u128(n))
}

#[test]
fn promotion_shares_card_pixels_and_avatar_replacement_preserves_the_banner() {
    let mut cache = PictureCache::default();
    let whose = (account(1), AvatarOwner::User(Uuid::nil()));
    let images = ImageCache::new(Arc::new(|| {}));
    let image = images.rgba(2, 2, vec![255; 16]);
    image.wait().unwrap();
    let row = cache.ask_avatar(&whose).unwrap().0;
    assert_eq!(cache.ask_avatar(&whose), None);
    let card = cache.ask_card(&whose, false).unwrap();
    assert!(!cache.landed_avatar(&whose, row, Ok(image.clone())));
    assert!(cache.landed_avatar(&whose, card, Ok(image.clone())));
    assert_eq!(
        cache
            .photos()
            .get(whose.0, &whose.1)
            .unwrap()
            .pixels()
            .signature(),
        image.pixels().signature()
    );
    let (revoked, is_card) = cache.refresh(&whose).unwrap();
    assert!(is_card);
    assert!(cache.landed_avatar(&whose, revoked, Err(MediaError::Unavailable)));
    assert!(!cache.landed_avatar(&whose, card, Ok(image.clone())));
    assert!(cache.landed_banner(&whose, card, Some(image)));
    assert!(cache.photos().get(whose.0, &whose.1).is_none());
    assert!(cache.get(whose.0, Uuid::nil()).unwrap().banner.is_some());
}

#[test]
fn scope_lag_retirement_and_readd_only_affect_this_account() {
    let mut cache = PictureCache::default();
    let owner = AvatarOwner::Webhook(Uuid::nil());
    let whose = (account(1), owner.clone());
    let other = (account(2), owner.clone());
    let old = cache.ask_avatar(&whose).unwrap().0;
    cache.ask_avatar(&other);
    cache.ask_card(&(whose.0, AvatarOwner::User(Uuid::nil())), false);
    assert_eq!(
        cache.changed(whose.0, Some(&owner.source())),
        std::slice::from_ref(&owner)
    );
    assert_eq!(
        cache.changed(whose.0, Some(&MediaSource::ServerIcon)).len(),
        0
    );
    assert_eq!(cache.changed(whose.0, None).len(), 2);
    assert!(cache.remove_account(whose.0));
    assert_eq!(cache.changed(whose.0, None).len(), 0);
    assert_eq!(cache.changed(other.0, None), std::slice::from_ref(&owner));
    let current = cache.ask_avatar(&whose).unwrap().0;
    cache.landed_avatar(&whose, old, Err(MediaError::Unavailable));
    assert_eq!(cache.retry(whose.0).len(), 0);
    cache.landed_avatar(&whose, current, Err(MediaError::Unavailable));
    assert_eq!(cache.retry(whose.0), [owner]);
}

#[test]
fn eviction_fences_in_flight_results_and_keeps_recent_negative_entries() {
    let mut cache = PictureCache::default();
    let account = account(1);
    let whose = |n| (account, AvatarOwner::User(Uuid::from_u128(n)));
    let first = cache.ask_avatar(&whose(0)).unwrap().0;
    for n in 1..=MAX_ENTRIES {
        cache.ask_avatar(&whose(n as u128));
    }
    assert_eq!(cache.entries.len(), MAX_ENTRIES);
    assert!(!cache.entries.contains_key(&whose(0)));
    cache.ask_avatar(&whose(0));
    cache.landed_avatar(&whose(0), first, Err(MediaError::Unavailable));
    assert_eq!(cache.retry(account).len(), 0);
    let card = cache.ask_card(&whose(0), false).unwrap();
    cache.card_failed(&whose(0), first);
    assert!(cache.ask_card(&whose(0), false).is_none());
    cache.card_failed(&whose(0), card);
    assert!(cache.ask_card(&whose(0), false).is_some());
}

#[test]
fn a_failed_read_is_read_again_when_asked_until_its_asks_run_out() {
    let mut cache = PictureCache::default();
    let whose = (account(1), AvatarOwner::User(Uuid::nil()));
    let mut ticket = cache.ask_avatar(&whose).unwrap().0;
    for _ in 0..ASKED_RETRIES {
        cache.landed_avatar(&whose, ticket, Err(MediaError::TaskStopped));
        ticket = cache.ask_avatar(&whose).unwrap().0;
        // A read that is out is not started twice.
        assert_eq!(cache.ask_avatar(&whose), None);
    }
    cache.landed_avatar(&whose, ticket, Err(MediaError::TaskStopped));
    assert_eq!(cache.ask_avatar(&whose), None);
    // A reconnect reads it again and starts the asks over.
    assert_eq!(cache.retry(whose.0), std::slice::from_ref(&whose.1));
    let (ticket, _) = cache.refresh(&whose).unwrap();
    cache.landed_avatar(&whose, ticket, Err(MediaError::TaskStopped));
    assert!(cache.ask_avatar(&whose).is_some());
}

#[test]
fn a_picture_that_did_not_decode_is_dropped_and_read_again() {
    let mut cache = PictureCache::default();
    let whose = (account(1), AvatarOwner::User(Uuid::nil()));
    let images = ImageCache::new(Arc::new(|| {}));
    let broken = images.load_scaled(&b"not a picture"[..], 32.0, 1.0);
    assert!(broken.wait().is_err());
    let ticket = cache.ask_avatar(&whose).unwrap().0;
    cache.landed_avatar(&whose, ticket, Ok(broken));
    assert!(cache.get(whose.0, Uuid::nil()).unwrap().avatar.is_none());
    assert_eq!(cache.retry(whose.0), std::slice::from_ref(&whose.1));
    let ticket = cache.ask_avatar(&whose).unwrap().0;
    let image = images.rgba(2, 2, vec![255; 16]);
    image.wait().unwrap();
    assert!(cache.landed_avatar(&whose, ticket, Ok(image)));
    assert!(cache.photos().get(whose.0, &whose.1).is_some());
    assert_eq!(cache.ask_avatar(&whose), None);
    assert_eq!(cache.retry(whose.0), []);
}

#[test]
fn a_failure_asking_again_cannot_help_waits_for_a_reconnect() {
    let mut cache = PictureCache::default();
    let whose = (account(1), AvatarOwner::User(Uuid::nil()));
    let ticket = cache.ask_avatar(&whose).unwrap().0;
    cache.landed_avatar(&whose, ticket, Err(MediaError::TooLarge));
    assert_eq!(cache.ask_avatar(&whose), None);
    assert_eq!(cache.retry(whose.0), std::slice::from_ref(&whose.1));
}

#[test]
fn a_card_owner_is_read_again_at_the_card_size() {
    let mut cache = PictureCache::default();
    let whose = (account(1), AvatarOwner::User(Uuid::nil()));
    let card = cache.ask_card(&whose, false).unwrap();
    cache.landed_avatar(&whose, card, Err(MediaError::TaskStopped));
    assert!(matches!(cache.ask_avatar(&whose), Some((_, true))));
}
