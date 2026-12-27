//! Finding the entries of an audit log that involve a person, from what somebody types. The server
//! filters by an account's id only and names who acted by username only, so every client matches the
//! entries that it has read itself. Owns the matching; reading is `audit_filter`'s request.

use std::collections::HashSet;

use papo_sdk::Uuid;

use crate::AuditEvent;
use crate::member_groups::fold;

/// How much of an id it takes before it is looked for: less would find people by accident.
const ID_LEAST: usize = 8;

/// Somebody of the server, as the search finds them.
#[derive(Clone, Copy, Debug)]
pub struct KnownPerson<'a> {
    /// Their account.
    pub id: Uuid,
    /// The name that they go by.
    pub name: &'a str,
    /// Their username, without the @.
    pub username: Option<&'a str>,
}

/// The people that a text means, looked up once for any number of entries.
#[derive(Clone, Debug)]
pub struct AuditPersonSearch {
    /// What was typed, folded and without the @. Empty for a lone @.
    handle: String,
    is_for_everyone: bool,
    ids: HashSet<Uuid>,
    /// Folded.
    usernames: HashSet<String>,
}

impl AuditPersonSearch {
    /// Looks `typed` up among `people`: part of a name, part of an @username, or the start of an id.
    /// Nothing typed means everyone.
    #[must_use]
    pub fn new<'a>(typed: &str, people: impl IntoIterator<Item = KnownPerson<'a>>) -> Self {
        let query = fold(typed);
        let handle = query.strip_prefix('@').unwrap_or(&query).to_owned();
        let mut search = Self {
            handle,
            is_for_everyone: query.is_empty(),
            ids: HashSet::new(),
            usernames: HashSet::new(),
        };
        if search.is_for_everyone {
            return search;
        }
        for person in people {
            let username = person.username.map(fold);
            let is_named = fold(person.name).contains(&query);
            let is_found = is_named
                || username.as_deref().is_some_and(|name| search.names(name))
                || (query.len() >= ID_LEAST && person.id.to_string().starts_with(&query));
            if is_found {
                search.ids.insert(person.id);
            }
            if is_named {
                search.usernames.extend(username);
            }
        }
        search
    }

    /// Whether the person acted in `event`, or it was done to them.
    #[must_use]
    pub fn involves(&self, event: &AuditEvent) -> bool {
        self.finds(event.actor.as_deref(), event.target)
    }

    /// As [`Self::involves`], from who acted (a username) and whom it was done to.
    #[must_use]
    pub fn finds(&self, actor: Option<&str>, target: Option<Uuid>) -> bool {
        if self.is_for_everyone {
            return true;
        }
        let acted = actor.map(fold).is_some_and(|username| {
            // Somebody who has left is found by the username that the log kept.
            self.names(&username) || self.usernames.contains(&username)
        });
        acted || target.is_some_and(|id| self.ids.contains(&id))
    }

    fn names(&self, folded_username: &str) -> bool {
        !self.handle.is_empty() && folded_username.contains(&self.handle)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIA: Uuid = Uuid::from_u128(0x1234_5678_0000_4000_8000_0000_0000_0001);
    const TOMAS: Uuid = Uuid::from_u128(0x8765_4321_0000_4000_8000_0000_0000_0002);

    fn search(typed: &str) -> AuditPersonSearch {
        let people = [
            KnownPerson {
                id: LIA,
                name: "Lía",
                username: Some("amelia"),
            },
            KnownPerson {
                id: TOMAS,
                name: "tomas",
                username: Some("tomas"),
            },
        ];
        AuditPersonSearch::new(typed, people)
    }

    #[test]
    fn nothing_typed_keeps_everything() {
        assert!(search("  ").finds(None, None));
    }

    #[test]
    fn a_nickname_finds_what_they_did_and_what_was_done_to_them() {
        let lia = search("lia");
        assert!(lia.finds(Some("amelia"), None));
        assert!(lia.finds(Some("tomas"), Some(LIA)));
        assert!(!lia.finds(Some("tomas"), Some(TOMAS)));
        assert!(!lia.finds(None, None));
    }

    #[test]
    fn a_username_finds_also_somebody_who_has_left() {
        assert!(search("@gone").finds(Some("Gone.Away"), None));
        assert!(!search("@").finds(Some("tomas"), Some(TOMAS)));
    }

    #[test]
    fn an_id_is_found_from_eight_characters_on() {
        assert!(search("87654321").finds(None, Some(TOMAS)));
        assert!(!search("8765432").finds(None, Some(TOMAS)));
    }
}
