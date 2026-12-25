//! The notifications that the loopback server keeps for its account, and a server that answers for
//! them late or not at all. Every observation still travels through the real SDK boundary.

use std::sync::Arc;

use papo_sdk_ui::sdk;
use serde_json::json;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
};

/// One notification, as the backend makes it for a message.
#[derive(Clone, uniffi::Record)]
pub struct FfiProofNotification {
    /// Where the message is. The account need not have such a channel, as after it was deleted.
    pub channel_id: String,
    /// The message. Without one the server gets a message with this text, and nobody hears of it.
    #[uniffi(default = None)]
    pub message_id: Option<String>,
    /// Who wrote it, by the creation order of the seeded members; none when nobody says.
    #[uniffi(default = None)]
    pub member: Option<u32>,
    /// Whether the text begins with a mention of the account.
    #[uniffi(default = false)]
    pub mentions_account: bool,
    /// The message's text, or what the backend cut it down to.
    pub content: String,
    /// Whether the account has read it.
    #[uniffi(default = false)]
    pub is_read: bool,
    /// When it was made, in microseconds since 1970. Each has a time of its own, which names it.
    pub created_at_us: i64,
}

#[uniffi::export]
impl FfiProductionProof {
    /// Gives the account these notifications in place of those it had, without announcing them.
    /// Works before the first login too.
    ///
    /// # Errors
    /// Rejects a member that was not seeded, an identity that is none and a time that cannot be
    /// written; preserves fixture closure and task failure.
    pub async fn set_notifications(
        &self,
        server: FfiProofServer,
        notifications: Vec<FfiProofNotification>,
    ) -> Result<(), FfiError> {
        let account = self
            .registered_user(server)
            .parse()
            .map_err(|_| FfiError::InvalidInput)?;
        let rows = notifications
            .into_iter()
            .map(|notification| self.inbox_row(server, notification))
            .collect::<Result<Vec<_>, _>>()?;
        self.with_server(server, move |server| async move {
            let rows = rows
                .into_iter()
                .map(serde_json::from_value)
                .collect::<Result<_, _>>()
                .map_err(|_| FfiError::InvalidInput)?;
            server
                .set_notifications(account, rows)
                .await
                .map_err(failure)
        })
        .await
    }

    /// Holds the next page of notifications, after the server has made it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_notifications(
        &self,
        server: FfiProofServer,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let path = self.inbox_path(server);
        let hold = self
            .with_server(server, move |server| async move {
                server.hold_next_rest("GET", &path).await.map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Answers the next request for a page of notifications with a server error.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn fail_next_notifications(&self, server: FfiProofServer) -> Result<(), FfiError> {
        let path = self.inbox_path(server);
        self.with_server(server, move |server| async move {
            server
                .fail_next_rest("GET", &path, 500)
                .await
                .map_err(failure)
        })
        .await
    }

    /// Answers the next request to mark notifications as read with a server error, and marks none.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn fail_next_notification_marking(
        &self,
        server: FfiProofServer,
    ) -> Result<(), FfiError> {
        let path = format!("/users/{}/read_notification", self.registered_user(server));
        self.with_server(server, move |server| async move {
            server
                .fail_next_rest("PUT", &path, 500)
                .await
                .map_err(failure)
        })
        .await
    }
}

impl FfiProductionProof {
    fn inbox_path(&self, server: FfiProofServer) -> String {
        format!("/users/{}/notifications", self.registered_user(server))
    }

    /// As the backend writes it.
    fn inbox_row(
        &self,
        server: FfiProofServer,
        notification: FfiProofNotification,
    ) -> Result<serde_json::Value, FfiError> {
        let created_at_us = notification.created_at_us;
        let created_at = chrono::DateTime::from_timestamp_micros(created_at_us)
            .ok_or(FfiError::InvalidInput)?
            .to_rfc3339_opts(chrono::SecondsFormat::Micros, true);
        let author = notification
            .member
            .map(|member| self.member_id(server, member))
            .transpose()?;
        let mut content = notification.content;
        if notification.mentions_account {
            let account = self.registered_user(server);
            content = format!("@mention(<@{account}>) {content}");
        }
        let message = notification
            .message_id
            .unwrap_or_else(|| made_id(0x6500, created_at_us));
        Ok(json!({
            "id": made_id(0x6600, created_at_us),
            "message_id": message,
            "channel_id": notification.channel_id,
            "author_id": author,
            "message_content": content,
            "read": notification.is_read,
            "created_at": created_at,
        }))
    }
}

/// An identity of the kind that `prefix` stands for, out of a time.
fn made_id(prefix: u128, time_us: i64) -> String {
    let base = prefix << 112 | 0x4000_8000_0000_0000_0000;
    sdk::Uuid::from_u128(base + u128::from(time_us.unsigned_abs())).to_string()
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;
    use crate::{
        production_proof::FfiProofConfig,
        test_support::{MemorySecrets, TestResult},
    };

    #[test]
    fn a_login_finds_the_notifications_as_they_were_prepared() -> TestResult {
        let directory = tempfile::tempdir()?;
        let proof = FfiProductionProof::open(
            directory.path().to_string_lossy().into_owned(),
            FfiProofConfig {
                messages_per_channel: 1,
                members: 3,
                channels: 2,
            },
            Arc::new(MemorySecrets::default()),
        )?;
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?;
        let result = runtime.block_on(async {
            let server = FfiProofServer::Primary;
            let channel = proof.channel_ids(server)[0].clone();
            let message = proof.message_ids(server, 0)?[0].clone();
            let mention = FfiProofNotification {
                channel_id: channel.clone(),
                message_id: Some(message.clone()),
                member: Some(1),
                mentions_account: true,
                content: "are you there?".into(),
                is_read: false,
                created_at_us: 1_767_225_600_000_002,
            };
            let other = FfiProofNotification {
                message_id: None,
                member: None,
                mentions_account: false,
                is_read: true,
                created_at_us: 1_767_225_600_000_001,
                ..mention.clone()
            };
            proof
                .set_notifications(server, vec![mention, other])
                .await?;

            let session = proof.login(server).await?;
            let patience = Duration::from_secs(10);
            tokio::time::timeout(patience, proof.wait_online(Arc::clone(&session))).await??;
            let notifications = session.notifications()?;
            let records = notifications.inbox(None).await?.records;
            let views: Vec<_> = records.iter().map(|record| record.snapshot()).collect();
            assert_eq!(views.len(), 2);
            assert!(views[0].actual_mention && !views[1].actual_mention);
            assert_eq!(views[0].message_id, Some(message));
            assert_eq!(views[0].author_id, Some(proof.member_id(server, 1)?));
            assert_eq!(views[1].author_id, None);
            assert_eq!([views[0].read, views[1].read], [Some(false), Some(true)]);

            proof.fail_next_notification_marking(server).await?;
            let unread = vec![Arc::clone(&records[0])];
            assert!(notifications.mark_read(unread.clone()).await.is_err());
            let still = notifications.inbox(None).await?.records[0].snapshot();
            assert_eq!(still.read, Some(false));
            notifications.mark_read(unread).await?;
            let marked = notifications.inbox(None).await?.records[0].snapshot();
            assert_eq!(marked.read, Some(true));

            proof.fail_next_notifications(server).await?;
            assert!(notifications.inbox(None).await.is_err());
            Ok(())
        });
        proof.shutdown()?;
        result
    }
}
