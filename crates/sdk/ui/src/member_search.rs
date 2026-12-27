//! Finding people of one server by what somebody types, for the lists in which they are given a role
//! or banned. Banned people are found too; which of them a list shows is the client's.

use crate::{MemberItem, display_name, member_groups::fold, people};
use papo_sdk::ResourceSnapshot;

/// The shortest beginning of an ID that finds somebody: fewer characters are part of many names.
const LEAST_ID_CHARS: usize = 8;

/// Everyone on the server whom `query` finds, by name whatever the case and the accents of Latin
/// letters. It is a part of the nickname or the username, `@` before it leaves only the username, and
/// eight or more characters can also be how the ID begins. An empty query finds everyone.
#[must_use]
pub fn find_members(snapshot: &ResourceSnapshot, query: &str) -> Vec<MemberItem> {
    let query = Query::new(query);
    let mut found: Vec<_> = snapshot
        .members
        .iter()
        .map(|id| people::person(snapshot, id))
        .filter(|person| query.finds(person))
        .map(|person| (sort_name(&person), person))
        .collect();
    found.sort_by(|(name, person), (other_name, other)| {
        name.cmp(other_name)
            .then_with(|| person.username.cmp(&other.username))
            .then_with(|| person.id.cmp(&other.id))
    });
    found.into_iter().map(|(_, person)| person).collect()
}

fn sort_name(person: &MemberItem) -> String {
    display_name(person.nickname.as_deref(), person.username.as_deref())
        .map(fold)
        .unwrap_or_default()
}

/// What was typed, folded.
struct Query {
    text: String,
    is_username: bool,
}

impl Query {
    fn new(typed: &str) -> Self {
        let folded = fold(typed);
        match folded.strip_prefix('@') {
            Some(username) => Self {
                text: username.to_owned(),
                is_username: true,
            },
            None => Self {
                text: folded,
                is_username: false,
            },
        }
    }

    fn finds(&self, person: &MemberItem) -> bool {
        let has = |name: &Option<String>| {
            name.as_deref()
                .is_some_and(|name| fold(name).contains(&self.text))
        };
        if self.is_username {
            return !self.text.is_empty() && has(&person.username);
        }
        self.text.is_empty()
            || has(&person.nickname)
            || has(&person.username)
            || (self.text.len() >= LEAST_ID_CHARS && person.id.to_string().starts_with(&self.text))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use papo_sdk::Uuid;

    fn person(nickname: Option<&str>, username: &str) -> MemberItem {
        MemberItem {
            id: Uuid::from_u128(0x4000_0000_0000_4000_8000_0000_0000_0007),
            username: Some(username.into()),
            nickname: nickname.map(Into::into),
            roles: Vec::new(),
            banned: None,
        }
    }

    fn finds(query: &str, person: &MemberItem) -> bool {
        Query::new(query).finds(person)
    }

    #[test]
    fn a_person_is_found_by_either_name_whatever_the_case_and_the_accents() {
        let agata = person(Some("Ágata Souza"), "asouza");
        for query in ["", "  ", "agata", "ÁGATA", "sou", "asou", "@asou"] {
            assert!(finds(query, &agata), "{query}");
        }
        assert!(!finds("lia", &agata));
    }

    #[test]
    fn an_at_sign_leaves_only_the_username_and_alone_finds_nobody() {
        assert!(!finds("@", &person(None, "lia")));
        assert!(!finds("@agata", &person(Some("Ágata"), "asouza")));
    }

    #[test]
    fn only_a_long_beginning_of_an_id_finds_somebody() {
        let lia = person(None, "lia");
        assert!(finds("40000000", &lia));
        assert!(finds("40000000-0000-4000", &lia));
        assert!(!finds("4000000", &lia));
        assert!(!finds("00000000-0000", &lia));
    }
}
