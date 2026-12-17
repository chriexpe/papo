//! Generated wire record; transport and policy belong to other modules.

/// Wire record for `BanAccount`. Optional fields follow the pinned `OpenAPI` contract.
#[derive(Clone, Default, PartialEq, serde::Deserialize, serde::Serialize)]
pub struct BanAccount {
    /// Backend `id` field.
    pub r#id: String,
    /// Backend `username` field.
    pub r#username: String,
}
