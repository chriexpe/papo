//! The people of the loopback server: who is there, what someone's profile says, and a server that
//! answers late or refuses. Every observation still travels through the real SDK boundary.

use std::{collections::BTreeSet, sync::Arc};

use papo_sdk_ui::sdk;
use papo_test_server::EncodedMedia;

use crate::{
    activity::FfiPresenceMark,
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_owned_gifs::fixture_gif,
    production_proof_seed::failure,
};

/// What a seeded member's profile holds besides the username.
#[derive(Clone, Default, uniffi::Record)]
pub struct FfiProofProfile {
    /// Absent for someone who goes by the username.
    #[uniffi(default = None)]
    pub nickname: Option<String>,
    /// What they say about themselves.
    #[uniffi(default = None)]
    pub description: Option<String>,
    /// Which of the server's roles they have, by the order of `set_roles`.
    #[uniffi(default = [])]
    pub roles: Vec<u32>,
    /// Whether they have a banner: one dark red pixel.
    #[uniffi(default = false)]
    pub has_banner: bool,
}

#[uniffi::export]
impl FfiProductionProof {
    /// States what everyone hears about a seeded member from now on, and announces it with the
    /// nickname that the member has by now. Before the first login it is part of what the account
    /// hears first, and it stays through reconnections.
    ///
    /// # Errors
    /// Rejects a member that was not seeded and `Unknown`; preserves fixture closure and task
    /// failure.
    pub async fn set_presence(
        &self,
        server: FfiProofServer,
        member: u32,
        presence: FfiPresenceMark,
        status_message: Option<String>,
    ) -> Result<(), FfiError> {
        let id = self.member_id(server, member)?;
        let status = match presence {
            FfiPresenceMark::Available => "online",
            FfiPresenceMark::Away => "away",
            FfiPresenceMark::Busy => "busy",
            FfiPresenceMark::Offline => "offline",
            FfiPresenceMark::Unknown => return Err(FfiError::InvalidInput),
        };
        self.with_server(server, move |server| async move {
            server
                .set_presence(&id, status, status_message.as_deref())
                .await
                .map_err(failure)
        })
        .await
    }

    /// Gives the server these roles, each with a colour of its own, in place of those it had. An
    /// account that is signed in finds them when it reads the server again.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn set_roles(
        &self,
        server: FfiProofServer,
        names: Vec<String>,
    ) -> Result<(), FfiError> {
        // The SDK does not take a list in which a role says nothing about what it allows.
        let roles: Vec<sdk::Role> = (0..)
            .zip(names)
            .map(|(index, name)| {
                serde_json::from_value(serde_json::json!({
                    "id": role_id(index),
                    "name": name,
                    "color": role_colour(index),
                    "permissions": {},
                }))
                .map_err(|_| FfiError::InvalidInput)
            })
            .collect::<Result<_, _>>()?;
        self.with_server(server, move |server| async move {
            server.set_roles(roles).await;
            Ok(())
        })
        .await
    }

    /// Replaces what a seeded member's profile holds. As on the backend, an account that is signed
    /// in hears of changed roles at once, of the nickname with the next presence, and of the rest
    /// when it asks again.
    ///
    /// # Errors
    /// Rejects a member that was not seeded; preserves fixture closure and task failure.
    pub async fn set_member_profile(
        &self,
        server: FfiProofServer,
        member: u32,
        profile: FfiProofProfile,
    ) -> Result<(), FfiError> {
        let seeded = self.seed(server).member(member)?;
        let banner = profile.has_banner.then(|| banner_id(member));
        let details = sdk::UserProfile {
            id: seeded.id,
            username: seeded.username,
            created_at: seeded.created_at,
            nickname: profile.nickname.map_or_default(Into::into),
            description: profile.description,
            banner_media: banner.clone(),
            roles: Some(profile.roles.into_iter().map(role).collect()),
            ..sdk::UserProfile::default()
        };
        self.with_server(server, move |server| async move {
            if let Some(banner) = banner {
                server
                    .set_encoded_media(EncodedMedia {
                        path: format!("/media/{banner}"),
                        bytes: fixture_gif(96),
                        users: BTreeSet::default(),
                        etag: None,
                        status: 200,
                        content_range: None,
                        ranges: true,
                    })
                    .await
                    .map_err(failure)?;
            }
            server.set_profile(details).await.map_err(failure)
        })
        .await
    }

    /// Holds the next answer to a request for profiles, after the server has made it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_profiles(
        &self,
        server: FfiProofServer,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let hold = self
            .with_server(server, |server| async move {
                server
                    .hold_next_rest("POST", PROFILES)
                    .await
                    .map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Answers the next request for profiles with a server error.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn fail_next_profiles(&self, server: FfiProofServer) -> Result<(), FfiError> {
        self.with_server(server, |server| async move {
            server
                .fail_next_rest("POST", PROFILES, 500)
                .await
                .map_err(failure)
        })
        .await
    }

    /// Refuses to open the next direct conversation, as the backend does between two people of whom
    /// one blocked the other.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn refuse_next_direct_conversation(
        &self,
        server: FfiProofServer,
    ) -> Result<(), FfiError> {
        self.with_server(server, |server| async move {
            let problem = serde_json::json!({
                "type": "/errors/dm-blocked", "title": "Blocked", "status": 403,
            });
            server
                .queue_operation_response("POST", "/dms", 403, problem)
                .await
                .map_err(failure)
        })
        .await
    }
}

const PROFILES: &str = "/users/profile_batch";

impl FfiProductionProof {
    pub(super) fn member_id(
        &self,
        server: FfiProofServer,
        member: u32,
    ) -> Result<String, FfiError> {
        self.seed(server)
            .member(member)?
            .id
            .ok_or(FfiError::InvalidInput)
    }
}

fn banner_id(member: u32) -> String {
    sdk::Uuid::from_u128(0x6300_0000_0000_4000_8000_0000_0000_0000 + u128::from(member)).to_string()
}

fn role(index: u32) -> sdk::RoleSummary {
    sdk::RoleSummary {
        id: Some(role_id(index)),
        color: Some(role_colour(index).to_owned()),
        ..sdk::RoleSummary::default()
    }
}

fn role_id(index: u32) -> String {
    sdk::Uuid::from_u128(0x6400_0000_0000_4000_8000_0000_0000_0000 + u128::from(index)).to_string()
}

fn role_colour(index: u32) -> &'static str {
    ["#E0A030", "#4090E0", "#50B070"][index as usize % 3]
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;
    use crate::{
        error::{FfiProblemKind, FfiRequestFailure},
        member_groups::FfiMemberGroupKind,
        operation_result::FfiOperationError,
        production_proof::FfiProofConfig,
        test_support::{MemorySecrets, TestResult},
    };

    #[test]
    fn a_login_finds_the_people_as_they_were_prepared() -> TestResult {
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
            let message = Some("Back at four".to_owned());
            proof
                .set_presence(server, 1, FfiPresenceMark::Away, message.clone())
                .await?;
            let profile = FfiProofProfile {
                nickname: Some("Lia".into()),
                description: Some("Bakes".into()),
                roles: vec![0],
                has_banner: true,
            };
            proof.set_roles(server, vec!["Kitchen".into()]).await?;
            proof.set_member_profile(server, 1, profile).await?;
            let member = proof.member_id(server, 1)?;

            let session = proof.login(server).await?;
            let patience = Duration::from_secs(10);
            tokio::time::timeout(patience, proof.wait_online(Arc::clone(&session))).await??;
            let online = tokio::time::timeout(patience, async {
                loop {
                    let groups = session.observe_member_groups().snapshot();
                    if matches!(groups.kind, FfiMemberGroupKind::Grouped) {
                        return groups.online;
                    }
                    tokio::task::yield_now().await;
                }
            })
            .await?;
            let row = online
                .iter()
                .find(|row| row.member.id == member)
                .ok_or("the member is not online")?;
            assert!(matches!(row.presence, Some(FfiPresenceMark::Away)));
            assert_eq!(row.status_message, message);

            session.load_profiles(vec![member.clone()]).await?;
            let profiles = session.observe_profiles().snapshot().items;
            assert_eq!(profiles[0].member.nickname.as_deref(), Some("Lia"));
            assert_eq!(profiles[0].member.roles[0].name.as_deref(), Some("Kitchen"));
            assert_eq!(profiles[0].description.as_deref(), Some("Bakes"));
            assert_eq!(profiles[0].banner_media.as_deref(), Some(&*banner_id(1)));

            proof.refuse_next_direct_conversation(server).await?;
            let refusal = session.operations().open_direct_conversation(member).await;
            assert!(matches!(
                refusal,
                Err(FfiOperationError::Session {
                    reason: FfiError::Request {
                        reason: FfiRequestFailure::Problem {
                            status: 403,
                            kind: FfiProblemKind::DirectMessageBlocked,
                        }
                    }
                })
            ));
            Ok(())
        });
        proof.shutdown()?;
        result
    }
}
