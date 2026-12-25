//! Owns counted live gateway presence, what tests state in its place and bounded updates; leaves
//! identity and socket ownership outside.

use std::collections::{BTreeMap, BTreeSet};

use papo_api::wire::UserProfile;
use serde_json::{Value, json};
use tokio::sync::broadcast;

use crate::{Error, TestServer};

impl TestServer {
    /// States what everyone hears about this person from now on, whether or not they are connected,
    /// and announces it: `status` is `online`, `away`, `busy` or `offline`. Before a sign-in it is
    /// part of the first `presence_sync`, and it stays through reconnections. As on the backend, the
    /// announcement carries the nickname that the person has by now.
    ///
    /// # Errors
    /// Returns [`Error::Configuration`] for a status the backend does not have.
    pub async fn set_presence(
        &self,
        user_id: &str,
        status: &str,
        status_message: Option<&str>,
    ) -> Result<(), Error> {
        if !["online", "away", "busy", "offline"].contains(&status) {
            return Err(Error::Configuration);
        }
        let mut state = self.state.lock().await;
        let nickname = state
            .resources
            .profiles
            .get(user_id)
            .and_then(|profile| profile.nickname.as_deref().map(str::to_owned));
        let stated = Stated {
            status: status.to_owned(),
            message: status_message.map(str::to_owned),
        };
        state
            .presence
            .state(user_id, nickname.as_deref(), None, stated);
        Ok(())
    }
}

#[derive(Clone)]
pub(crate) struct Update {
    recipient: Option<String>,
    recipient_client: Option<String>,
    excluded: BTreeSet<String>,
    pub(crate) payload: Value,
}

impl Update {
    #[cfg(test)]
    pub(crate) fn visible_to(&self, user_id: &str) -> bool {
        self.visible_to_client(user_id, "")
    }

    pub(crate) fn visible_to_client(&self, user_id: &str, client_id: &str) -> bool {
        if let Some(target_client) = self.recipient_client.as_deref() {
            return target_client == client_id;
        }
        self.recipient
            .as_deref()
            .is_none_or(|recipient| recipient == user_id)
            && !self.excluded.contains(user_id)
    }
}

/// What a test says of someone. It wins over what their connections say.
#[derive(Clone)]
struct Stated {
    status: String,
    message: Option<String>,
}

pub(crate) struct Presence {
    connections: BTreeMap<String, usize>,
    stated: BTreeMap<String, Stated>,
    updates: broadcast::Sender<Update>,
}

impl Presence {
    pub(crate) fn new() -> Self {
        let (updates, _) = broadcast::channel(256);
        Self {
            connections: BTreeMap::new(),
            stated: BTreeMap::new(),
            updates,
        }
    }

    #[cfg(test)]
    pub(crate) fn join(&mut self, user_id: &str) -> (Value, broadcast::Receiver<Update>) {
        self.join_with_voice(user_id, &BTreeMap::new())
    }

    pub(crate) fn join_with_voice(
        &mut self,
        user_id: &str,
        voice_by_user: &BTreeMap<String, Vec<String>>,
    ) -> (Value, broadcast::Receiver<Update>) {
        let count = self.connections.entry(user_id.to_owned()).or_default();
        *count += 1;
        if *count == 1 && !self.stated.contains_key(user_id) {
            self.emit(None, update(user_id, "online"));
        }
        let updates = self.updates.subscribe();
        let mut users: BTreeSet<&str> = self.connections.keys().map(String::as_str).collect();
        for member_id in voice_by_user.keys() {
            users.insert(member_id.as_str());
        }
        users.extend(self.stated.keys().map(String::as_str));
        let members: Vec<_> = users
            .into_iter()
            .map(|member_id| {
                let channels = voice_by_user.get(member_id).cloned().unwrap_or_default();
                let stated = self.stated.get(member_id);
                json!({
                    "user_id": member_id,
                    "status": stated.map_or("online", |stated| stated.status.as_str()),
                    "status_message": stated.and_then(|stated| stated.message.as_deref()),
                    "user_voice": channels,
                })
            })
            .collect();
        (
            json!({"type": "presence_sync", "members": members}),
            updates,
        )
    }

    /// States what everyone hears of someone who changed their own profile. Without a `status` it is
    /// the one they had, which nobody stated for someone who is merely there.
    pub(crate) fn profile_changed(&mut self, profile: &UserProfile, status: Option<&str>) {
        let Some(user_id) = profile.id.as_deref() else {
            return;
        };
        let stated = Stated {
            status: status
                .or_else(|| Some(self.stated.get(user_id)?.status.as_str()))
                .unwrap_or("online")
                .to_owned(),
            message: profile.status_message.as_deref().map(str::to_owned),
        };
        self.state(
            user_id,
            profile.nickname.as_deref(),
            profile.typing.as_deref(),
            stated,
        );
    }

    fn state(
        &mut self,
        user_id: &str,
        nickname: Option<&str>,
        typing: Option<&str>,
        stated: Stated,
    ) {
        let mut announced = update(user_id, &stated.status);
        announced["status_message"] = json!(stated.message);
        announced["typing"] = json!(typing);
        announced["nickname"] = json!(nickname);
        self.emit(None, announced);
        self.stated.insert(user_id.to_owned(), stated);
    }

    pub(crate) fn user_registered(&self, user_id: &str) {
        self.emit(None, json!({"type": "user_join", "user_id": user_id}));
    }

    pub(crate) fn emit(&self, recipient: Option<&str>, payload: Value) {
        let _ = self.updates.send(Update {
            recipient: recipient.map(str::to_owned),
            recipient_client: None,
            excluded: BTreeSet::new(),
            payload,
        });
    }

    pub(crate) fn emit_to_client(&self, client_id: &str, payload: Value) {
        let _ = self.updates.send(Update {
            recipient: None,
            recipient_client: Some(client_id.to_owned()),
            excluded: BTreeSet::new(),
            payload,
        });
    }

    pub(crate) fn emit_except(&self, excluded: BTreeSet<String>, payload: Value) {
        let _ = self.updates.send(Update {
            recipient: None,
            recipient_client: None,
            excluded,
            payload,
        });
    }

    pub(crate) fn leave(&mut self, user_id: &str) {
        let Some(count) = self.connections.get_mut(user_id) else {
            return;
        };
        *count -= 1;
        if *count == 0 {
            self.connections.remove(user_id);
            if !self.stated.contains_key(user_id) {
                self.emit(None, update(user_id, "offline"));
            }
        }
    }
}

fn update(user_id: &str, status: &str) -> Value {
    json!({"type": "presence_update", "user_id": user_id, "status": status, "status_message": null, "typing": null, "nickname": null})
}

#[cfg(test)]
mod tests {
    //! Owns pure counted-presence tests; leaves connection lifetime and delivery to integration tests.

    use super::*;

    #[test]
    fn second_connection_does_not_duplicate_members_or_online_updates() {
        let mut presence = Presence::new();
        let (_, mut updates) = presence.join("member");
        let (snapshot, _) = presence.join("member");
        assert_eq!(snapshot["members"].as_array().map(Vec::len), Some(1));
        assert!(matches!(
            updates.try_recv(),
            Err(broadcast::error::TryRecvError::Empty)
        ));
    }

    #[test]
    fn only_last_connection_leaving_reports_offline() {
        let mut presence = Presence::new();
        let (_, mut updates) = presence.join("member");
        presence.join("member");
        presence.leave("member");
        assert!(matches!(
            updates.try_recv(),
            Err(broadcast::error::TryRecvError::Empty)
        ));
        presence.leave("member");
        assert_eq!(updates.try_recv().unwrap().payload["status"], "offline");
    }

    fn away() -> Stated {
        Stated {
            status: "away".into(),
            message: Some("Back at four".into()),
        }
    }

    #[test]
    fn without_a_statement_only_the_connected_are_told_of() {
        let mut presence = Presence::new();
        let (snapshot, _) = presence.join("member");
        assert_eq!(
            snapshot,
            json!({"type": "presence_sync", "members": [{
                "user_id": "member", "status": "online", "status_message": null, "user_voice": [],
            }]})
        );
    }

    #[test]
    fn a_statement_is_announced_and_waits_for_those_who_come_later() {
        let mut presence = Presence::new();
        let (_, mut updates) = presence.join("reader");
        presence.state("member", Some("Lia"), None, away());
        let announced = updates.try_recv().unwrap().payload;
        assert_eq!(announced["status"], "away");
        assert_eq!(announced["status_message"], "Back at four");
        assert_eq!(announced["nickname"], "Lia");
        let (snapshot, _) = presence.join("later");
        let member = &snapshot["members"][1];
        assert_eq!(member["user_id"], "member");
        assert_eq!(member["status"], "away");
        assert_eq!(member["status_message"], "Back at four");
    }

    #[test]
    fn a_statement_wins_over_connections() {
        let mut presence = Presence::new();
        let (_, mut updates) = presence.join("reader");
        presence.state("member", Some("Lia"), None, away());
        updates.try_recv().unwrap();
        let (snapshot, _) = presence.join("member");
        assert_eq!(snapshot["members"][0]["status"], "away");
        presence.leave("member");
        assert!(matches!(
            updates.try_recv(),
            Err(broadcast::error::TryRecvError::Empty)
        ));
    }
}

#[cfg(test)]
mod audience_tests {
    //! Owns pure account filtering and bounded-broadcast proofs; leaves frame transport outside.
    use super::*;

    #[test]
    fn filtered_history_event_is_one_broadcast_not_one_per_reader() {
        let mut presence = Presence::new();
        let (_, mut updates) = presence.join("reader");
        let excluded = (0..10_000).map(|index| format!("denied-{index}")).collect();
        presence.emit_except(excluded, json!({"type": "heartbeat_ack"}));
        let update = updates.try_recv().unwrap();
        assert!(update.visible_to("reader"));
        assert!(!update.visible_to("denied-9999"));
        assert!(matches!(
            updates.try_recv(),
            Err(broadcast::error::TryRecvError::Empty)
        ));
    }
}
