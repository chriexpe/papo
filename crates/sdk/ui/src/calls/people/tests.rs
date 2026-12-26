//! Who shows in a call and a room, and in which order.

use super::*;
use crate::calls::talkers::tests::{room, view};

#[test]
fn a_room_has_you_last_and_the_others_as_they_came() {
    let room = room(1, &[1, 2, 3], &[], &[3]);
    let people = room.people(Uuid::from_u128(1), &BTreeSet::from([Uuid::from_u128(2)]));
    let users: Vec<_> = people.iter().map(|person| person.user.as_u128()).collect();
    assert_eq!(users, [2, 3, 1]);
    assert!(people[0].talking && !people[1].talking);
    assert_eq!(people[1].audio, PersonAudio::MicOff);
    assert!(people[2].you);
}

#[test]
fn a_call_shows_you_as_you_asked_and_the_others_as_announced() {
    let mut view = view(1, &[1, 2], &[], &[2]);
    view.settings.audio = LocalAudio::SoundOff { mic_was_off: false };
    view.settings.camera_on = true;
    let people = view.people(&BTreeSet::new());
    assert_eq!(people[0].audio, PersonAudio::MicOff);
    assert!(!people[0].camera);
    assert_eq!(people[1].audio, PersonAudio::SoundOff);
    assert!(people[1].you && people[1].camera);
}

#[test]
fn a_list_has_those_who_talk_first() {
    let talking = BTreeSet::from([Uuid::from_u128(3)]);
    let people = room(1, &[2, 3, 4], &[], &[]).people(Uuid::from_u128(4), &talking);
    let users: Vec<_> = in_list_order(people)
        .iter()
        .map(|person| person.user.as_u128())
        .collect();
    assert_eq!(users, [3, 2, 4]);
}
