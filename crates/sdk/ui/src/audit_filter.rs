//! What an audit log page is narrowed to, the same on every client: deleted messages only, one
//! family of actions, one channel, a period, and the order. Owns which part the server and the SDK
//! read, and the request for it; the words and the controls are the client's, and finding a person
//! is `audit_person`'s.

use papo_sdk::operations::audit::AuditRequest;
use papo_sdk::{HistoryOrder, Uuid};

use crate::{AuditEvent, AuditFamily};

/// How far back a log reaches.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum AuditPeriod {
    /// As far as the server keeps it.
    #[default]
    Any,
    /// Since the local day began.
    Today,
    /// The last seven times 24 hours.
    Week,
    /// The last thirty times 24 hours.
    Month,
}

impl AuditPeriod {
    /// Every period, in the order in which a menu lists them.
    pub const ALL: [AuditPeriod; 4] = [
        AuditPeriod::Any,
        AuditPeriod::Today,
        AuditPeriod::Week,
        AuditPeriod::Month,
    ];
}

/// Everything that narrows the log except a person.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AuditFilter {
    /// Deleted messages only.
    pub deleted: bool,
    /// One family of actions.
    pub family: Option<AuditFamily>,
    /// What happened in one channel.
    pub channel: Option<Uuid>,
    /// How far back.
    pub period: AuditPeriod,
    /// Oldest first rather than newest first.
    pub oldest_first: bool,
}

/// Microseconds in 24 hours.
const DAY_US: i64 = 86_400 * 1_000_000;

impl AuditFilter {
    /// The same filter with only what a request carries. A change to the rest reads nothing again.
    #[must_use]
    pub fn read_part(self) -> AuditFilter {
        AuditFilter {
            family: None,
            ..self
        }
    }

    /// The request for this filter, with `now_us` the current time and `today_start_us` the start of
    /// the local day, both in Unix microseconds. A cursor continues only the request that it came
    /// with, so the next pages take that one again instead of a new one.
    #[must_use]
    pub fn request(&self, now_us: i64, today_start_us: i64) -> AuditRequest {
        let since_us = match self.period {
            AuditPeriod::Any => None,
            AuditPeriod::Today => Some(today_start_us),
            AuditPeriod::Week => Some(now_us.saturating_sub(7 * DAY_US)),
            AuditPeriod::Month => Some(now_us.saturating_sub(30 * DAY_US)),
        };
        AuditRequest {
            // The request's `deletions` takes every `.delete` (channels, roles, emoji), and this is
            // about messages.
            action: self.deleted.then(|| "message.delete".to_owned()),
            since: since_us.and_then(rfc3339),
            order: self.oldest_first.then_some(HistoryOrder::Asc),
            channel: self.channel,
            ..AuditRequest::default()
        }
    }

    /// Whether `event` is of the family asked for.
    #[must_use]
    pub fn keeps(&self, event: &AuditEvent) -> bool {
        self.family
            .is_none_or(|family| event.family == Some(family))
    }
}

/// A Unix time in microseconds as RFC 3339, in UTC. None beyond the years that it can name.
fn rfc3339(at_us: i64) -> Option<String> {
    chrono::DateTime::from_timestamp_micros(at_us).map(|at| at.to_rfc3339())
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW_US: i64 = 1_796_292_000_000_000;

    #[test]
    fn deleted_messages_name_the_action_and_the_date_reaches_back() {
        let filter = AuditFilter {
            deleted: true,
            period: AuditPeriod::Week,
            oldest_first: true,
            ..AuditFilter::default()
        };
        let request = filter.request(NOW_US, NOW_US - 3_600_000_000);
        assert_eq!(request.action.as_deref(), Some("message.delete"));
        assert_eq!(request.since.as_deref(), Some("2026-11-26T10:00:00+00:00"));
        assert_eq!(request.order, Some(HistoryOrder::Asc));
        assert!(request.deletions.is_none());
    }

    #[test]
    fn today_starts_at_the_local_day_and_a_family_reads_nothing_again() {
        let today = AuditFilter {
            period: AuditPeriod::Today,
            ..AuditFilter::default()
        };
        let request = today.request(NOW_US, NOW_US - 3_600_000_000);
        assert_eq!(request.since.as_deref(), Some("2026-12-03T09:00:00+00:00"));
        let typed = AuditFilter {
            family: Some(AuditFamily::Roles),
            ..AuditFilter::default()
        };
        assert_eq!(typed.read_part(), AuditFilter::default());
    }
}
