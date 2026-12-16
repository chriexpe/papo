//! Channel-gated read-pool tests; no network, sleeps or elapsed-time assertions.

use std::{
    future::{Future, poll_fn},
    pin::pin,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    task::Poll,
    time::{Duration, Instant},
};

use super::*;

fn runtime() -> tokio::runtime::Runtime {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .expect("runtime")
}

fn fixture(path: &std::path::Path) -> Connection {
    let connection = Connection::open(path).expect("fixture");
    connection
        .pragma_update(None, "journal_mode", "WAL")
        .expect("WAL");
    connection
        .execute_batch("CREATE TABLE fixture(value INTEGER); INSERT INTO fixture VALUES (1)")
        .expect("schema");
    connection
}

#[test]
fn reads_are_bounded_and_canceled_callers_do_not_release_active_permits() {
    let directory = tempfile::tempdir().expect("directory");
    let path = directory.path().join("read.sqlite");
    let _connection = fixture(&path);
    let runtime = runtime();
    let pool = ReadPool::new(1).expect("pool");
    let first_pool = pool.clone();
    let first_path = path.clone();
    let (entered, waiting) = tokio::sync::oneshot::channel();
    let (release, gate) = mpsc::sync_channel(1);
    let first = runtime.spawn(async move {
        first_pool
            .query(first_path, move |transaction| {
                let value: i64 =
                    transaction.query_row("SELECT value FROM fixture", [], |row| row.get(0))?;
                let _ = entered.send(());
                gate.recv().expect("release");
                Ok(value)
            })
            .await
    });
    runtime.block_on(waiting).expect("first query entered");
    first.abort();
    runtime.block_on(async {
        assert!(first.await.expect_err("caller canceled").is_cancelled());
    });
    let ran = Arc::new(AtomicBool::new(false));
    let observed = Arc::clone(&ran);
    let mut second = pin!(pool.query(path, move |_| {
        observed.store(true, Ordering::SeqCst);
        Ok(())
    }));
    assert!(runtime.block_on(poll_fn(|context| Poll::Ready(
        second.as_mut().poll(context).is_pending()
    ))));
    assert!(!ran.load(Ordering::SeqCst));
    release.send(()).expect("release");
    runtime
        .block_on(second)
        .expect("second completes after first closes");
    assert!(ran.load(Ordering::SeqCst));
    assert!(pool.drain(Instant::now()).expect("drained"));
}

#[test]
fn drain_reports_active_queries_and_stops_new_admission() {
    let directory = tempfile::tempdir().expect("directory");
    let path = directory.path().join("drain.sqlite");
    let _connection = fixture(&path);
    let runtime = runtime();
    let pool = ReadPool::default();
    let active_pool = pool.clone();
    let active_path = path.clone();
    let (entered, waiting) = tokio::sync::oneshot::channel();
    let (release, gate) = mpsc::sync_channel(1);
    let active = runtime.spawn(async move {
        active_pool
            .query(active_path, move |_| {
                let _ = entered.send(());
                gate.recv().expect("release");
                Ok(())
            })
            .await
    });
    runtime.block_on(waiting).expect("query entered");
    runtime
        .block_on(pool.query(path.clone(), |_| Ok(())))
        .unwrap();
    assert_eq!(pool.idle_count(), 1);
    assert!(!pool.drain(Instant::now()).expect("deadline report"));
    assert_eq!(
        runtime.block_on(pool.query(path, |_| Ok(()))),
        Err(WorkerError::AdmissionClosed)
    );
    assert_eq!(pool.idle_count(), 0);
    release.send(()).expect("release");
    runtime.block_on(active).expect("task").expect("query");
    assert_eq!(pool.idle_count(), 0, "closed pool cannot be repopulated");
    assert!(
        pool.drain(Instant::now() + Duration::from_secs(30))
            .expect("drained")
    );
}

#[test]
fn query_only_connection_rejects_writes_and_pragma_escape() {
    let directory = tempfile::tempdir().expect("directory");
    let path = directory.path().join("readonly.sqlite");
    let connection = fixture(&path);
    let runtime = runtime();
    let pool = ReadPool::default();
    let write = runtime.block_on(pool.query(path.clone(), |transaction| {
        transaction.execute("DELETE FROM fixture", [])
    }));
    assert!(matches!(write, Err(WorkerError::Sqlite { .. })));
    let escape = runtime.block_on(pool.query(path, |transaction| {
        transaction.execute_batch("PRAGMA query_only=OFF")
    }));
    assert!(matches!(escape, Err(WorkerError::Sqlite { .. })));
    assert_eq!(
        connection
            .query_row("SELECT COUNT(*) FROM fixture", [], |row| row
                .get::<_, i64>(0))
            .expect("rows"),
        1
    );
}

#[test]
fn completed_query_does_not_pin_wal_snapshot() {
    let directory = tempfile::tempdir().expect("directory");
    let path = directory.path().join("wal.sqlite");
    let connection = fixture(&path);
    let runtime = runtime();
    let pool = ReadPool::default();
    let rows: i64 = runtime
        .block_on(pool.query(path, |transaction| {
            transaction.query_row("SELECT COUNT(*) FROM fixture", [], |row| row.get(0))
        }))
        .expect("query");
    assert_eq!(rows, 1);
    connection
        .execute("INSERT INTO fixture VALUES (2)", [])
        .expect("write");
    let checkpoint: (i64, i64, i64) = connection
        .query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |row| {
            Ok((row.get(0)?, row.get(1)?, row.get(2)?))
        })
        .expect("checkpoint");
    assert_eq!(checkpoint, (0, 0, 0));
}

#[test]
fn canceled_read_retains_profile_lease_until_blocking_connection_closes() {
    let directory = tempfile::tempdir().expect("directory");
    let path = directory.path().join("lease-read.sqlite");
    let _connection = fixture(&path);
    let lease = crate::DataRoot::new(directory.path())
        .acquire()
        .expect("lease");
    let weak = Arc::downgrade(&lease);
    let pool = ReadPool::with_profile_lease(1, lease).expect("leased pool");
    let runtime = runtime();
    let active_pool = pool.clone();
    let (entered, waiting) = tokio::sync::oneshot::channel();
    let (release, gate) = mpsc::sync_channel(1);
    let active = runtime.spawn(async move {
        active_pool
            .query(path, move |_| {
                let _ = entered.send(());
                gate.recv().expect("release");
                Ok(())
            })
            .await
    });
    runtime.block_on(waiting).expect("query entered");
    active.abort();
    runtime.block_on(async {
        assert!(active.await.expect_err("canceled").is_cancelled());
    });
    drop(pool);
    assert!(weak.upgrade().is_some());
    release.send(()).expect("release");
    drop(runtime);
    assert!(weak.upgrade().is_none());
}

#[test]
fn idle_connections_are_reused_and_replacement_releases_them() {
    let directory = tempfile::tempdir().expect("directory");
    let path = directory.path().join("reuse.sqlite");
    let _connection = fixture(&path);
    let runtime = runtime();
    let pool = ReadPool::default();
    let first: i64 = runtime
        .block_on(pool.query(path.clone(), |tx| {
            tx.query_row("SELECT value FROM fixture", [], |row| row.get(0))
        }))
        .expect("first");
    assert_eq!(first, 1);
    assert_eq!(pool.idle_count(), 1);
    let observed = Arc::new(AtomicBool::new(false));
    let marker = Arc::clone(&observed);
    pool.inner.idle().connections[0]
        .connection
        .progress_handler(
            1,
            Some(move || {
                marker.store(true, Ordering::SeqCst);
                false
            }),
        )
        .unwrap();
    let second: i64 = runtime
        .block_on(pool.query(path.clone(), |tx| {
            tx.query_row("SELECT value FROM fixture", [], |row| row.get(0))
        }))
        .expect("second");
    assert_eq!(second, 1);
    assert!(
        observed.load(Ordering::SeqCst),
        "same connection was reused"
    );
    assert_eq!(pool.idle_count(), 1);
    pool.with_closed_path(&path, || assert_eq!(pool.idle_count(), 0));
    assert_eq!(pool.idle_count(), 0);
}

#[test]
fn canceled_query_and_idle_sibling_are_closed_before_rebuilding_an_open_database() {
    use crate::storage_worker::{
        StorageWorker, WorkerConfig,
        tests::{batch, finish, schema},
    };

    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("recovery.sqlite");
    let pool = Arc::new(ReadPool::default());
    let runtime = runtime();
    let mut worker =
        StorageWorker::shared_with_readers(WorkerConfig::default(), Arc::clone(&pool)).unwrap();
    let writer = worker
        .register(path.clone(), |db| {
            let version: u32 = db.pragma_query_value(None, "user_version", |row| row.get(0))?;
            if version > 1 {
                return Err(WorkerError::NewerSchema {
                    found: version,
                    supported: 1,
                });
            }
            schema(db)
        })
        .unwrap();
    runtime.block_on(writer.commit(batch())).unwrap();
    Connection::open(&path)
        .unwrap()
        .pragma_update(None, "user_version", 2)
        .unwrap();

    let (entered, waiting) = tokio::sync::oneshot::channel();
    let (release, blocked) = mpsc::sync_channel(1);
    let active_pool = Arc::clone(&pool);
    let active_path = path.clone();
    let active = runtime.spawn(async move {
        active_pool
            .query(active_path, move |tx| {
                let count: i64 =
                    tx.query_row("SELECT COUNT(*) FROM fixture", [], |row| row.get(0))?;
                entered.send(count).unwrap();
                blocked.recv().unwrap();
                Ok(())
            })
            .await
    });
    assert_eq!(runtime.block_on(waiting).unwrap(), 1);
    active.abort();
    assert!(runtime.block_on(active).unwrap_err().is_cancelled());
    runtime
        .block_on(pool.query(path.clone(), |_| Ok(())))
        .unwrap();
    assert_eq!(pool.idle_count(), 1);
    let gate = pool.inner.idle().gate(&path);
    assert!(
        gate.try_write().is_err(),
        "canceled callback still owns its path"
    );

    let mut reopen = pin!(writer.reopen());
    assert!(runtime.block_on(poll_fn(|cx| Poll::Ready(
        reopen.as_mut().poll(cx).is_pending()
    ))));
    release.send(()).unwrap();
    runtime.block_on(reopen).unwrap();
    assert_eq!(pool.idle_count(), 0);
    let count: i64 = runtime
        .block_on(pool.query(path.clone(), |tx| {
            tx.query_row("SELECT COUNT(*) FROM fixture", [], |row| row.get(0))
        }))
        .unwrap();
    assert_eq!(count, 0, "must read the newly initialized database");
    runtime.block_on(writer.close()).unwrap();
    pool.remove_database(&path).unwrap();
    assert!(!path.exists());
    assert_eq!(pool.idle_count(), 0);
    assert_eq!(
        finish(&mut worker).failures,
        [] as [crate::storage_worker::DatabaseFailure; 0]
    );
}

#[test]
fn removal_fences_new_queries_and_preserves_other_databases() {
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("removed.sqlite");
    let other = directory.path().join("other.sqlite");
    drop(fixture(&path));
    let _keep_other = fixture(&other);
    let pool = ReadPool::default();
    let runtime = runtime();
    runtime
        .block_on(pool.query(path.clone(), |_| Ok(())))
        .unwrap();
    let gate = pool.inner.idle().gate(&path);
    pool.with_closed_path(&path, || {
        assert!(gate.try_read().is_err());
        assert_eq!(pool.idle_count(), 0);
        runtime
            .block_on(pool.query(other.clone(), |_| Ok(())))
            .unwrap();
        super::super::connection::remove_database(&path).unwrap();
    });
    assert!(matches!(
        runtime.block_on(pool.query(path, |_| Ok(()))),
        Err(WorkerError::Sqlite { .. })
    ));
    assert_eq!(pool.idle_count(), 1, "other database remains cached");
    assert!(pool.drain(Instant::now()).unwrap());
    assert_eq!(pool.idle_count(), 0);
}
