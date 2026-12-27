//! The audit log that a test gives the fixture server, read in pages as on the backend. Nothing that
//! the fixture does is written into it, and who may read it is left out.

use std::cmp::Reverse;

use papo_api::{
    Uuid,
    wire::{AuditLogEntry, AuditLogList},
};
use serde_json::json;

use crate::{
    Error, TestServer,
    history::{instant, uuid},
    response::{Reply, problem},
    server::State,
};

/// The backend's page size.
const PAGE_LEN: usize = 100;

/// The entries with their time and id, by which the backend orders them; the oldest first.
#[derive(Default)]
pub(crate) struct AuditLog(Vec<((i128, Uuid), AuditLogEntry)>);

impl TestServer {
    /// Gives the server exactly this log, in any order.
    /// # Errors
    /// Returns [`Error::Configuration`] for an entry without a time or an id that can be read.
    pub async fn set_audit_log(&self, entries: Vec<AuditLogEntry>) -> Result<(), Error> {
        let mut log = entries
            .into_iter()
            .map(|entry| {
                let at_ns = instant(entry.created_at.as_deref().unwrap_or_default())?;
                let id = uuid(entry.id.as_deref().unwrap_or_default())?;
                Ok(((at_ns, id), entry))
            })
            .collect::<Result<Vec<_>, Error>>()?;
        log.sort_by_key(|(key, _)| *key);
        self.state.lock().await.audit_log = AuditLog(log);
        Ok(())
    }
}

pub(crate) fn handle(
    state: &State,
    method: &str,
    path: &str,
    query: &str,
    user: Option<&str>,
) -> Option<Reply> {
    if (method, path) != ("GET", "/admin/audit-logs") {
        return None;
    }
    if user.is_none() {
        return Some(problem(401, "unauthorized", path));
    }
    let page = state.audit_log.page(query);
    Some(page.map_or_else(
        |_| problem(400, "invalid-param", path),
        |page| Reply::json(200, json!(page)),
    ))
}

impl AuditLog {
    fn page(&self, query: &str) -> Result<AuditLogList, Error> {
        let get = |name: &str| {
            url::form_urlencoded::parse(query.as_bytes())
                .find(|(key, value)| key == name && !value.is_empty())
                .map(|(_, value)| value.into_owned())
        };
        let action = get("action");
        let entity = get("entity_type");
        let since = get("since").as_deref().map(instant).transpose()?;
        let until = get("until").as_deref().map(instant).transpose()?;
        let is_ascending = get("order").as_deref() == Some("asc");
        let last = match get("last_id") {
            Some(id) => {
                let id = uuid(&id)?;
                let known = self.0.iter().find(|((_, entry), _)| *entry == id);
                let Some((key, _)) = known else {
                    return Ok(AuditLogList {
                        logs: Some(Vec::new()),
                        has_more: Some(false),
                    });
                };
                Some(*key)
            }
            None => None,
        };
        let mut found: Vec<_> = self
            .0
            .iter()
            .filter(|(key, entry)| {
                (action.is_none() || entry.action == action)
                    && (entity.is_none() || entry.entity_type == entity)
                    && since.is_none_or(|since| key.0 >= since)
                    && until.is_none_or(|until| key.0 <= until)
                    && last.is_none_or(|last| {
                        if is_ascending {
                            *key > last
                        } else {
                            *key < last
                        }
                    })
            })
            .collect();
        if !is_ascending {
            found.sort_by_key(|(key, _)| Reverse(*key));
        }
        Ok(AuditLogList {
            has_more: Some(found.len() > PAGE_LEN),
            logs: Some(
                found
                    .into_iter()
                    .take(PAGE_LEN)
                    .map(|(_, entry)| entry.clone())
                    .collect(),
            ),
        })
    }
}
