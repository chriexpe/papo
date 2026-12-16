//! Generated gateway payloads; leaves transport and policy outside.
/// Backend `user_settings_update` payload; contains no client state.
#[derive(Clone, Default, serde::Deserialize, serde::Serialize)]
pub struct UserSettingsUpdateEvent {
    /// Backend `settings` field.
    pub settings: crate::wire::UserSettings,
}
