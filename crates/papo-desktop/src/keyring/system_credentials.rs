//! System credentials through Rune, backed by the macOS Keychain or Windows Credential Manager.
//!
//! Owns the mapping from a [`SecretKey`] to a system entry: one entry per
//! account and credential generation, named by the same parts the Secret
//! Service's attributes carry on Linux, so no two accounts or generations
//! share an entry. Queueing and fencing belong to `keyring`.
//!
//! Every credential call blocks and can show a system prompt (an access
//! request for an app whose signature changed, say), so each runs on a
//! blocking thread and the keyring worker awaits it. A read abandoned at exit
//! is left to finish there; the process is ending.

use papo_sdk::secret::{SecretKey, SecretStoreError, SecretValue};
use rune::credentials::{CredentialError, Credentials};

use super::Backend;
use crate::window::APP_ID;

/// The store's account field for every Papo entry. It names no server or
/// account: the service name identifies the entry.
const ACCOUNT: &str = "Papo sign-in";

/// The person's operating system store. Rune hands a headless run (`--script`,
/// `--snap`, or a process that made a headless runtime, as the shell's tests
/// do) and `RUNE_CREDENTIALS=memory` an in-memory store instead. A run under
/// `RUNE_DIRS_ROOT` still uses the person's store: its entries are keyed
/// like the real profile's, so isolate credentials with
/// `RUNE_CREDENTIALS=memory` too.
pub(crate) struct SystemCredentials {
    store: Credentials,
}

impl SystemCredentials {
    /// Whether this is the person's store rather than Rune's memory store.
    #[cfg(test)]
    pub(super) fn is_persistent(&self) -> bool {
        self.store.is_persistent()
    }
}

impl Default for SystemCredentials {
    fn default() -> SystemCredentials {
        SystemCredentials {
            store: Credentials::system(),
        }
    }
}

impl SystemCredentials {
    /// Runs `call` on the store from a blocking thread.
    async fn run<T: Send + 'static>(
        &self,
        call: impl FnOnce(Credentials) -> Result<T, CredentialError> + Send + 'static,
    ) -> Result<T, SecretStoreError> {
        let store = self.store.clone();
        // A thread that ended before answering may have changed the entry.
        let result = tokio::task::spawn_blocking(move || call(store))
            .await
            .map_err(|_| SecretStoreError::Failed)?
            .map_err(|error| category(&error));
        if let Err(error) = &result {
            log::warn!("credential call failed: {error}");
        }
        result
    }
}

impl Backend for SystemCredentials {
    async fn read(&mut self, key: SecretKey) -> Result<Option<Vec<u8>>, SecretStoreError> {
        let service = service(key);
        self.run(move |store| {
            let found = store.read(&service)?;
            Ok(found.map(|credential| credential.secret().to_vec()))
        })
        .await
    }

    async fn write(&mut self, key: SecretKey, value: SecretValue) -> Result<(), SecretStoreError> {
        let service = service(key);
        self.run(move |store| store.write(&service, ACCOUNT, value.expose()))
            .await
    }

    async fn delete(&mut self, key: SecretKey) -> Result<(), SecretStoreError> {
        let service = service(key);
        // Whether there was an entry to remove doesn't matter: absent is success.
        self.run(move |store| store.delete(&service).map(|_removed| ()))
            .await
    }
}

/// The credential service name of `key`'s entry: the app, then every part of
/// the key (the server's and the user's IDs, never an address or a name).
pub(super) fn service(key: SecretKey) -> String {
    let account = key.account();
    format!(
        "{APP_ID}.Credentials/{}/{}/{}",
        account.server(),
        account.user(),
        key.generation().get()
    )
}

/// The SDK's category for a credential failure. The OS's own text never leaves
/// this function.
fn category(error: &CredentialError) -> SecretStoreError {
    match error {
        CredentialError::Denied => SecretStoreError::AccessDenied,
        CredentialError::Unsupported => SecretStoreError::Unavailable,
        // The store's own failure says nothing of whether a change landed,
        // so the SDK reads the entry back before trusting it.
        CredentialError::Empty | CredentialError::Invalid | CredentialError::Failed(_) => {
            SecretStoreError::Failed
        }
    }
}
