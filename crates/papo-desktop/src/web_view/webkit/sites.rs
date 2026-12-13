//! Each provider's own WebKit data on macOS (§15.8, as `sites` keeps it on Linux): a persistent
//! `WKWebsiteDataStore` per site and profile, never the browser's or another site's. WebKit keeps
//! the store's files itself; Papo keeps only its identifier, in `<root>/<site>/store-id`, so two
//! profiles never share a site's cookies. Reports whether a site holds data, and clears it.
//!
//! Owns the identifiers and the stores. Which sites the settings list is the shell's.

use std::cell::RefCell;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::ptr::NonNull;

use block2::RcBlock;
use objc2::rc::Retained;
use objc2::{AnyThread, MainThreadMarker};
use objc2_foundation::{NSArray, NSDate, NSString, NSUUID};
use objc2_web_kit::{WKWebsiteDataRecord, WKWebsiteDataStore};

use crate::web_view::{Events, WebEvent};

/// The file in a site's folder that names its store.
const STORE_ID: &str = "store-id";

/// The sites' stores, on the main thread.
pub(super) struct Sites {
    root: PathBuf,
    mtm: MainThreadMarker,
    stores: RefCell<HashMap<String, Retained<WKWebsiteDataStore>>>,
}

impl Sites {
    pub(super) fn new(root: PathBuf, mtm: MainThreadMarker) -> Sites {
        Sites {
            root,
            mtm,
            stores: RefCell::new(HashMap::new()),
        }
    }

    /// `site`'s store, made the first time it is asked for.
    pub(super) fn store(&self, site: &str) -> Result<Retained<WKWebsiteDataStore>, String> {
        if let Some(store) = self.stores.borrow().get(site) {
            return Ok(store.clone());
        }
        let identifier = identifier(&self.root.join(site))?;
        // SAFETY: a store for an identifier, on the main thread (macOS 14, Papo's least).
        let store = unsafe { WKWebsiteDataStore::dataStoreForIdentifier(&identifier, self.mtm) };
        self.stores
            .borrow_mut()
            .insert(site.to_owned(), store.clone());
        Ok(store)
    }

    /// Reports whether `site` has data stored, once WebKit has looked.
    pub(super) fn report(&self, site: &str, events: Events) {
        match self.store(site) {
            Ok(store) => report(&store, site.to_owned(), events, self.mtm),
            Err(reason) => log::warn!("a site's data could not be read: {reason}"),
        }
    }

    /// Removes everything `site` stored, then reports it.
    pub(super) fn clear(&self, site: &str, events: Events) {
        let store = match self.store(site) {
            Ok(store) => store,
            Err(reason) => {
                log::warn!("a site's data could not be cleared: {reason}");
                return;
            }
        };
        let mtm = self.mtm;
        let site = site.to_owned();
        let cleared_store = store.clone();
        let done = RcBlock::new(move || report(&cleared_store, site.clone(), events.clone(), mtm));
        // SAFETY: a live store, on the main thread; WebKit calls `done` there once.
        unsafe {
            store.removeDataOfTypes_modifiedSince_completionHandler(
                &WKWebsiteDataStore::allWebsiteDataTypes(mtm),
                &NSDate::distantPast(),
                &done,
            );
        }
    }
}

/// Asks `store` for its records and reports whether `site` holds any.
fn report(store: &WKWebsiteDataStore, site: String, events: Events, mtm: MainThreadMarker) {
    let done = RcBlock::new(move |records: NonNull<NSArray<WKWebsiteDataRecord>>| {
        // SAFETY: the records WebKit lent for this call.
        let has_data = unsafe { records.as_ref() }.count() > 0;
        events(WebEvent::SiteData {
            site: site.clone(),
            has_data,
        });
    });
    // SAFETY: a live store, on the main thread; WebKit calls `done` there once.
    unsafe {
        store.fetchDataRecordsOfTypes_completionHandler(
            &WKWebsiteDataStore::allWebsiteDataTypes(mtm),
            &done,
        );
    }
}

/// The identifier saved in `folder`, or a new one saved there.
fn identifier(folder: &Path) -> Result<Retained<NSUUID>, String> {
    let file = folder.join(STORE_ID);
    if let Ok(saved) = fs::read_to_string(&file)
        && let Some(identifier) =
            NSUUID::initWithUUIDString(NSUUID::alloc(), &NSString::from_str(saved.trim()))
    {
        return Ok(identifier);
    }
    let identifier = NSUUID::UUID();
    fs::create_dir_all(folder).map_err(|error| format!("its folder: {error}"))?;
    fs::write(&file, identifier.UUIDString().to_string())
        .map_err(|error| format!("its identifier: {error}"))?;
    Ok(identifier)
}
