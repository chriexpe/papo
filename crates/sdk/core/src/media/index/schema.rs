//! The media index's schema: creating it in an empty file and moving an older one forward.
//! What the tables hold and how they are queried is `index`'s and its callers'.

use crate::storage_worker::WorkerError;
use rusqlite::Connection;

/// The index's schema version: 2 added `files.video_bytes` (the video space), 3 the instance a
/// file's bytes last matched its digest as (`checked_bytes`, `checked_modified_ns`).
const SCHEMA_VERSION: i64 = 3;

pub(in crate::media) fn initialize(connection: &mut Connection) -> Result<(), WorkerError> {
    let mut version: i64 = connection.pragma_query_value(None, "user_version", |row| row.get(0))?;
    if !(0..=SCHEMA_VERSION).contains(&version) {
        return Err(WorkerError::IntegrityCheckFailed);
    }
    if version == 0 {
        create(connection)?;
        version = 1;
    }
    if version == 1 {
        add_video_bytes(connection)?;
        version = 2;
    }
    if version == 2 {
        add_checks(connection)?;
    }
    for query in [
        "SELECT digest,last_used,video_bytes,checked_bytes,checked_modified_ns FROM files LIMIT 0",
        "SELECT account,source,digest,metadata FROM refs LIMIT 0",
        "SELECT account,channel,opened_order FROM history_access LIMIT 0",
    ] {
        connection
            .prepare(query)
            .map_err(|_| WorkerError::IntegrityCheckFailed)?;
    }
    Ok(())
}

/// Creates version 1 in an empty index; the steps after it bring it to the current one.
fn create(connection: &mut Connection) -> Result<(), WorkerError> {
    let tables: i64 = connection.query_row(
        "SELECT count(*) FROM sqlite_schema WHERE type='table'",
        [],
        |row| row.get(0),
    )?;
    if tables != 0 {
        return Err(WorkerError::IntegrityCheckFailed);
    }
    connection.execute_batch(
        "CREATE TABLE files(digest BLOB PRIMARY KEY CHECK(length(digest)=32),last_used INTEGER NOT NULL);
         CREATE TABLE refs(account BLOB NOT NULL,source BLOB NOT NULL,digest BLOB NOT NULL REFERENCES files(digest),metadata BLOB NOT NULL,PRIMARY KEY(account,source));
         CREATE INDEX refs_digest ON refs(digest);
         CREATE INDEX files_lru ON files(last_used,digest);
         CREATE TABLE history_access(account BLOB NOT NULL,channel BLOB NOT NULL,opened_order INTEGER NOT NULL,PRIMARY KEY(account,channel));
         CREATE INDEX history_access_order ON history_access(opened_order);
         PRAGMA user_version=1;"
    )?;
    Ok(())
}

/// Version 1 to 2: a file kept in the video space carries its length; every file already
/// held stays in the ordinary cache.
fn add_video_bytes(connection: &mut Connection) -> Result<(), WorkerError> {
    let transaction = connection.transaction()?;
    transaction.execute_batch(
        "ALTER TABLE files ADD COLUMN video_bytes INTEGER CHECK(video_bytes IS NULL OR video_bytes>=0);
         CREATE INDEX files_video_lru ON files(last_used,digest) WHERE video_bytes IS NOT NULL;",
    )?;
    transaction.pragma_update(None, "user_version", 2)?;
    transaction.commit()?;
    Ok(())
}

/// Version 2 to 3: what a file was when its bytes last matched its digest, so a later launch
/// needn't hash it again; unknown for every file held before.
fn add_checks(connection: &mut Connection) -> Result<(), WorkerError> {
    let transaction = connection.transaction()?;
    transaction.execute_batch(
        "ALTER TABLE files ADD COLUMN checked_bytes INTEGER CHECK(checked_bytes IS NULL OR checked_bytes>=0);
         ALTER TABLE files ADD COLUMN checked_modified_ns INTEGER;",
    )?;
    transaction.pragma_update(None, "user_version", 3)?;
    transaction.commit()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    //! Moving a version 1 or 2 index forward, and refusing one from a newer build.
    use super::*;

    #[test]
    fn a_version_1_index_gains_the_video_space_and_keeps_its_files_ordinary() {
        let mut connection = Connection::open_in_memory().unwrap();
        connection
            .execute_batch(
                "CREATE TABLE files(digest BLOB PRIMARY KEY CHECK(length(digest)=32),last_used INTEGER NOT NULL);
                 CREATE TABLE refs(account BLOB NOT NULL,source BLOB NOT NULL,digest BLOB NOT NULL REFERENCES files(digest),metadata BLOB NOT NULL,PRIMARY KEY(account,source));
                 CREATE TABLE history_access(account BLOB NOT NULL,channel BLOB NOT NULL,opened_order INTEGER NOT NULL,PRIMARY KEY(account,channel));
                 INSERT INTO files VALUES(zeroblob(32),7);
                 PRAGMA user_version=1;",
            )
            .unwrap();
        initialize(&mut connection).unwrap();
        let version: i64 = connection
            .pragma_query_value(None, "user_version", |row| row.get(0))
            .unwrap();
        assert_eq!(version, SCHEMA_VERSION);
        let video_bytes: Option<i64> = connection
            .query_row("SELECT video_bytes FROM files", [], |row| row.get(0))
            .unwrap();
        assert_eq!(video_bytes, None);
        let checked: (Option<i64>, Option<i64>) = connection
            .query_row(
                "SELECT checked_bytes,checked_modified_ns FROM files",
                [],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .unwrap();
        assert_eq!(checked, (None, None), "no file was checked yet");
        initialize(&mut connection).unwrap();
    }

    #[test]
    fn a_version_2_index_gains_the_checks_and_keeps_its_kept_videos() {
        let mut connection = Connection::open_in_memory().unwrap();
        connection
            .execute_batch(
                "CREATE TABLE files(digest BLOB PRIMARY KEY CHECK(length(digest)=32),last_used INTEGER NOT NULL,video_bytes INTEGER CHECK(video_bytes IS NULL OR video_bytes>=0));
                 CREATE INDEX files_video_lru ON files(last_used,digest) WHERE video_bytes IS NOT NULL;
                 CREATE TABLE refs(account BLOB NOT NULL,source BLOB NOT NULL,digest BLOB NOT NULL REFERENCES files(digest),metadata BLOB NOT NULL,PRIMARY KEY(account,source));
                 CREATE TABLE history_access(account BLOB NOT NULL,channel BLOB NOT NULL,opened_order INTEGER NOT NULL,PRIMARY KEY(account,channel));
                 INSERT INTO files VALUES(zeroblob(32),7,4096);
                 PRAGMA user_version=2;",
            )
            .unwrap();
        initialize(&mut connection).unwrap();
        let version: i64 = connection
            .pragma_query_value(None, "user_version", |row| row.get(0))
            .unwrap();
        assert_eq!(version, SCHEMA_VERSION);
        let row: (Option<i64>, Option<i64>) = connection
            .query_row("SELECT video_bytes,checked_bytes FROM files", [], |row| {
                Ok((row.get(0)?, row.get(1)?))
            })
            .unwrap();
        assert_eq!(row, (Some(4096), None));
    }

    #[test]
    fn an_index_from_a_newer_build_is_refused() {
        let mut connection = Connection::open_in_memory().unwrap();
        connection
            .pragma_update(None, "user_version", SCHEMA_VERSION + 1)
            .unwrap();
        assert!(matches!(
            initialize(&mut connection),
            Err(WorkerError::IntegrityCheckFailed)
        ));
    }

    #[test]
    fn a_missing_table_after_initialization_reopens_the_live_writer_and_retries_the_read() {
        use crate::media::{MediaSource, MediaStore};
        use crate::storage_tests::{Fixture, account, address};

        let fixture = Fixture::new();
        let store = MediaStore::new(fixture.storage()).unwrap();
        let owner = account(&address(1), 1);
        let source = MediaSource::Attachment(crate::Uuid::from_u128(1));
        fixture.runtime().block_on(async {
            assert!(store.reference(owner, &source).await.unwrap().is_none());
            let connection = Connection::open(fixture.root().media_index()).unwrap();
            connection.execute_batch("DROP TABLE refs").unwrap();
            drop(connection);
            assert!(store.reference(owner, &source).await.unwrap().is_none());
        });
    }
}
