//! Owns pure tests of what a request makes of the channels; leaves serving and events to integration
//! tests.

use super::*;

/// `a`, `b`, the category `c` with `d` in it, and `e`, from the first place to the fifth.
fn resources() -> Resources {
    let mut resources = Resources::default();
    for (position, (id, kind, parent)) in (1..).zip([
        ("a", "text", None),
        ("b", "voice", None),
        ("c", CATEGORY, None),
        ("d", "text", Some("c")),
        ("e", "text", None),
    ]) {
        let channel = Channel {
            id: Some(id.into()),
            name: Some(id.into()),
            r#type: Some(kind.into()),
            parent_id: parent.map(Into::into),
            position: Some(position),
            topic: Some("Bread".into()),
            permissions: Some(Vec::new()),
            ..Channel::default()
        };
        resources.channels.insert(id.into(), channel);
    }
    resources
}

fn order(resources: &Resources) -> Vec<(i64, &str)> {
    let mut order: Vec<_> = resources
        .channels
        .iter()
        .map(|(id, channel)| (channel.position.unwrap(), id.as_str()))
        .collect();
    order.sort_unstable();
    order
}

fn refusal(changed: Result<Changed, Refusal>) -> Option<Refusal> {
    changed.err()
}

#[test]
fn the_channels_between_two_places_make_room_for_the_one_that_moves() {
    let mut resources = resources();
    let down = json!({"old_position": 1, "new_position": 4});
    assert!(change_position(&mut resources, "a", &down).is_ok());
    assert_eq!(
        order(&resources),
        [(1, "b"), (2, "c"), (3, "d"), (4, "a"), (5, "e")]
    );
    let up = json!({"old_position": 5, "new_position": 2});
    assert!(change_position(&mut resources, "e", &up).is_ok());
    assert_eq!(
        order(&resources),
        [(1, "b"), (2, "e"), (3, "c"), (4, "d"), (5, "a")]
    );
}

#[test]
fn a_move_changes_the_category_only_when_it_names_one() {
    let mut resources = resources();
    let place = |parent: Option<&str>| match parent {
        Some(parent) => json!({"old_position": 4, "new_position": 4, "parent_id": parent}),
        None => json!({"old_position": 4, "new_position": 4}),
    };
    for (named, expected) in [(None, Some("c")), (Some(""), None), (Some("c"), Some("c"))] {
        assert!(change_position(&mut resources, "d", &place(named)).is_ok());
        assert_eq!(resources.channels["d"].parent_id.as_deref(), expected);
    }
}

#[test]
fn a_move_that_cannot_be_leaves_every_place() {
    let mut resources = resources();
    let before = json!(resources.channels);
    for (id, body, expected) in [
        (
            "a",
            json!({"old_position": 2, "new_position": 3}),
            Refusal::Moved,
        ),
        (
            "a",
            json!({"old_position": 1, "new_position": 0}),
            Refusal::Invalid,
        ),
        (
            "a",
            json!({"old_position": 1, "new_position": 6}),
            Refusal::Invalid,
        ),
        (
            "a",
            json!({"old_position": 1, "new_position": 2, "parent_id": "b"}),
            Refusal::NotFound,
        ),
        (
            "c",
            json!({"old_position": 3, "new_position": 2, "parent_id": "c"}),
            Refusal::Invalid,
        ),
        (
            "z",
            json!({"old_position": 1, "new_position": 2}),
            Refusal::NotFound,
        ),
    ] {
        assert_eq!(
            refusal(change_position(&mut resources, id, &body)),
            Some(expected)
        );
    }
    assert_eq!(json!(resources.channels), before);
}

#[test]
fn a_name_is_taken_once_and_a_topic_stays_until_it_is_replaced() {
    let mut resources = resources();
    let taken = rename(&mut resources, "a", &json!({"name": "b"}));
    assert_eq!(refusal(taken), Some(Refusal::NameTaken));
    assert!(rename(&mut resources, "a", &json!({"name": "a"})).is_ok());
    assert_eq!(resources.channels["a"].topic.as_deref(), Some("Bread"));
    assert!(rename(&mut resources, "a", &json!({"name": "a", "topic": ""})).is_ok());
    assert_eq!(resources.channels["a"].topic, None);
}

#[test]
fn roles_are_listed_by_id_and_the_last_one_leaves_the_channel_open() {
    let mut resources = resources();
    let body = json!({"permissions": {"read_channel": true}});
    for role in ["2", "1"] {
        assert!(overwrite(&mut resources, "a", role, &body).is_ok());
    }
    let listed = |resources: &Resources| -> Vec<String> {
        let entries = resources.channels["a"].permissions.clone().unwrap();
        entries
            .into_iter()
            .filter_map(|entry| entry.role_id)
            .collect()
    };
    assert_eq!(listed(&resources), ["1", "2"]);
    for role in ["1", "2"] {
        assert!(remove_overwrite(&mut resources, "a", role).is_ok());
    }
    assert_eq!(listed(&resources), [""; 0]);
}
