//! What the loopback server's audit log says. The SDK reads it in pages and interprets it as it does
//! a backend's.

use std::collections::BTreeMap;

use papo_sdk_ui::sdk;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_seed::failure,
};

const MAX_ENTRIES: usize = 1_000;

/// One entry of the log.
#[derive(Clone, uniffi::Record)]
pub struct FfiProofAuditEntry {
    /// The backend's code of what was done, such as `message.delete`.
    pub action: String,
    /// When, in Unix microseconds.
    pub at_us: i64,
    /// The username of who did it.
    pub actor: String,
    /// The seeded member whom it was done to.
    #[uniffi(default = None)]
    pub target: Option<u32>,
    /// The text channel in which it happened, by the order of the fixture.
    #[uniffi(default = None)]
    pub channel: Option<u32>,
    /// The name that the log keeps of what was made or changed.
    #[uniffi(default = None)]
    pub name: Option<String>,
}

#[uniffi::export]
impl FfiProductionProof {
    /// Gives the server exactly this log. Nothing that happens on the loopback server is added.
    ///
    /// # Errors
    /// Rejects more than 1,000 entries, a time that cannot be written, and a member or channel that
    /// was not seeded; preserves fixture closure and task failure.
    pub async fn set_audit_log(
        &self,
        server: FfiProofServer,
        entries: Vec<FfiProofAuditEntry>,
    ) -> Result<(), FfiError> {
        if entries.len() > MAX_ENTRIES {
            return Err(FfiError::InvalidInput);
        }
        let entries = (0_u128..)
            .zip(entries)
            .map(|(place, entry)| self.audit_entry(server, place, entry))
            .collect::<Result<Vec<_>, _>>()?;
        self.with_server(server, move |server| async move {
            server.set_audit_log(entries).await.map_err(failure)
        })
        .await
    }
}

impl FfiProductionProof {
    fn audit_entry(
        &self,
        server: FfiProofServer,
        place: u128,
        entry: FfiProofAuditEntry,
    ) -> Result<sdk::operations::audit::AuditLogEntry, FfiError> {
        let at =
            chrono::DateTime::from_timestamp_micros(entry.at_us).ok_or(FfiError::InvalidInput)?;
        let mut metadata = BTreeMap::new();
        if let Some(channel) = entry.channel {
            let channel = self.seed(server).channel(channel)?;
            metadata.insert("channel_id".to_owned(), channel.into());
        }
        if let Some(name) = entry.name {
            metadata.insert("name".to_owned(), name.into());
        }
        let target = entry
            .target
            .map(|member| self.member_id(server, member))
            .transpose()?;
        Ok(sdk::operations::audit::AuditLogEntry {
            id: Some(
                sdk::Uuid::from_u128(0x6600_0000_0000_4000_8000_0000_0000_0000 + place).to_string(),
            ),
            actor_username: Some(entry.actor),
            action: Some(entry.action),
            entity_type: None,
            target_user_id: target,
            metadata: Some(metadata),
            created_at: Some(at.to_rfc3339_opts(chrono::SecondsFormat::Micros, true)),
        })
    }
}
