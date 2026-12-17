//! Generated wire record; transport and policy belong to other modules.

/// Wire record for `BanPreview`. Optional fields follow the pinned `OpenAPI` contract.
#[derive(Clone, Default, PartialEq, serde::Deserialize, serde::Serialize)]
pub struct BanPreview {
    /// Backend `affected` field.
    pub r#affected: Vec<super::BanAccount>,
    /// Backend `exempt` field.
    pub r#exempt: Vec<super::BanAccount>,
}
