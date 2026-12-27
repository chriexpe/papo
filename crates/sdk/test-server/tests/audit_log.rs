//! Owns TCP proofs of the audit log's pages; what an entry means is the SDK's.

#[expect(dead_code, reason = "nothing here is announced, so nobody listens")]
mod test_client;

use papo_api::wire::{AuditLogEntry, AuditLogList};
use papo_test_server::{Config, Error, TestServer};
use test_client::Account;

/// One more than the backend puts into a page.
const ENTRIES: usize = 101;

fn id(ordinal: usize) -> String {
    format!("66000000-0000-4000-8000-{ordinal:012x}")
}

/// Two entries share every second, so that only their ids order them.
fn entry(ordinal: usize) -> AuditLogEntry {
    let second = ordinal / 2;
    AuditLogEntry {
        id: Some(id(ordinal)),
        action: Some(
            if ordinal == 0 {
                "message.delete"
            } else {
                "role.create"
            }
            .into(),
        ),
        created_at: Some(format!("2026-01-01T00:00:{second:02}Z")),
        ..AuditLogEntry::default()
    }
}

async fn page(account: &Account, query: &str) -> Result<(Vec<String>, bool), Error> {
    let list: AuditLogList = account.get(&format!("/admin/audit-logs{query}")).await?;
    let ids = list.logs.unwrap_or_default().into_iter();
    Ok((
        ids.filter_map(|entry| entry.id).collect(),
        list.has_more.unwrap_or_default(),
    ))
}

#[tokio::test]
async fn a_log_is_read_in_pages_from_either_end() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    server
        .set_audit_log((0..ENTRIES).map(entry).collect())
        .await?;
    let account = Account::register(&server, "reader").await?;
    for (order, first, last) in [("desc", 1, 0), ("asc", ENTRIES - 2, ENTRIES - 1)] {
        let (ids, has_more) = page(&account, &format!("?order={order}")).await?;
        assert_eq!((ids.len(), ids.last()), (100, Some(&id(first))));
        assert!(has_more);
        let next = format!("?order={order}&last_id={}", id(first));
        assert_eq!(page(&account, &next).await?, (vec![id(last)], false));
    }
    server.shutdown().await
}

#[tokio::test]
async fn a_log_is_narrowed_by_action_and_time() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    server.set_audit_log((0..6).map(entry).collect()).await?;
    let account = Account::register(&server, "reader").await?;
    let deleted = page(&account, "?action=message.delete").await?;
    assert_eq!(deleted, (vec![id(0)], false));
    let since = page(&account, "?since=2026-01-01T00:00:02Z").await?;
    assert_eq!(since, (vec![id(5), id(4)], false));
    server.shutdown().await
}
