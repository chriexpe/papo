//! What narrows an audit log, as the shared SDK UI defines it for every client: the request for a
//! filter, and the entries that involve a person. Native clients own the words and the controls.

use std::sync::Arc;

use papo_sdk_ui as ui;

use crate::{
    audit_events::FfiAuditFamily, error::FfiError, identity::parse_uuid,
    operation_audit::FfiAuditRequest, session::FfiSession,
};

/// How far back a log reaches.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiAuditPeriod {
    /// As far as the server keeps it.
    Any,
    /// Since the local day began.
    Today,
    /// The last seven times 24 hours.
    Week,
    /// The last thirty times 24 hours.
    Month,
}

impl From<ui::AuditPeriod> for FfiAuditPeriod {
    fn from(value: ui::AuditPeriod) -> Self {
        match value {
            ui::AuditPeriod::Any => Self::Any,
            ui::AuditPeriod::Today => Self::Today,
            ui::AuditPeriod::Week => Self::Week,
            ui::AuditPeriod::Month => Self::Month,
        }
    }
}

impl From<FfiAuditPeriod> for ui::AuditPeriod {
    fn from(value: FfiAuditPeriod) -> Self {
        match value {
            FfiAuditPeriod::Any => Self::Any,
            FfiAuditPeriod::Today => Self::Today,
            FfiAuditPeriod::Week => Self::Week,
            FfiAuditPeriod::Month => Self::Month,
        }
    }
}

/// Periods in the order defined by the shared SDK UI.
#[uniffi::export]
pub fn audit_periods() -> Vec<FfiAuditPeriod> {
    ui::AuditPeriod::ALL.into_iter().map(Into::into).collect()
}

/// Everything that narrows the log except a person. A change of the family alone needs no new
/// request, because the client keeps the entries whose `family` it is.
#[derive(Clone, uniffi::Record)]
pub struct FfiAuditFilter {
    /// Deleted messages only.
    pub deleted: bool,
    /// One family of actions.
    pub family: Option<FfiAuditFamily>,
    /// What happened in one channel, by its UUID.
    pub channel: Option<String>,
    /// How far back.
    pub period: FfiAuditPeriod,
    /// Oldest first rather than newest first.
    pub oldest_first: bool,
}

/// The request for this filter, with the current time and the start of the local day in Unix
/// microseconds. The pages after the first take the same request again: a cursor continues no other.
///
/// # Errors
/// Rejects a channel that is not a UUID.
#[uniffi::export]
#[allow(
    clippy::needless_pass_by_value,
    reason = "UniFFI hands exported functions owned values."
)]
pub fn audit_request(
    filter: FfiAuditFilter,
    now_us: i64,
    today_start_us: i64,
) -> Result<FfiAuditRequest, FfiError> {
    let filter = ui::AuditFilter {
        deleted: filter.deleted,
        // No request carries it.
        family: None,
        channel: filter.channel.as_deref().map(parse_uuid).transpose()?,
        period: filter.period.into(),
        oldest_first: filter.oldest_first,
    };
    Ok(filter.request(now_us, today_start_us).into())
}

/// The people that a typed text means, looked up once for any number of entries.
#[derive(uniffi::Object)]
pub struct FfiAuditPersonSearch {
    inner: ui::AuditPersonSearch,
}

#[uniffi::export]
impl FfiAuditPersonSearch {
    /// Whether the person acted in an event (`actor`, a username), or it was done to them (`target`,
    /// a UUID).
    #[must_use]
    #[allow(
        clippy::needless_pass_by_value,
        reason = "UniFFI hands exported functions owned values."
    )]
    pub fn finds(&self, actor: Option<String>, target: Option<String>) -> bool {
        let target = target.as_deref().and_then(|id| parse_uuid(id).ok());
        self.inner.finds(actor.as_deref(), target)
    }
}

#[uniffi::export]
impl FfiSession {
    /// Looks a text up among the members that this account knows now: part of a name, part of an
    /// @username, or the start of an id. An empty text finds every entry.
    #[must_use]
    pub fn audit_person_search(&self, typed: &str) -> Arc<FfiAuditPersonSearch> {
        let members = ui::PeopleService::new(self.inner.clone()).members();
        let people = members.snapshot.iter().map(|member| ui::KnownPerson {
            id: member.id,
            name: ui::display_name(member.nickname.as_deref(), member.username.as_deref())
                .unwrap_or_default(),
            username: member.username.as_deref(),
        });
        Arc::new(FfiAuditPersonSearch {
            inner: ui::AuditPersonSearch::new(typed, people),
        })
    }
}
