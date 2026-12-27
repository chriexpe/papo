//! The filter keywords of a message search, and which of them a search offers.
use crate::search_draft::FfiSearchScope;
use papo_sdk_ui::sdk;

/// Canonical shared search filter keyword.
#[derive(Clone, uniffi::Enum)]
pub enum FfiSearchKeyword {
    /// Filter by message author.
    From,
    /// Filter by conversation.
    In,
    /// Filter by supported message contents, such as links or files.
    Has,
    /// Filter by a mentioned person.
    Mentions,
    /// Filter to the shared interval before a calendar date.
    Before,
    /// Filter to the shared interval after a calendar date.
    After,
    /// Filter to a calendar day, month or year.
    During,
}
impl From<sdk::SearchKeyword> for FfiSearchKeyword {
    fn from(value: sdk::SearchKeyword) -> Self {
        match value {
            sdk::SearchKeyword::From => Self::From,
            sdk::SearchKeyword::In => Self::In,
            sdk::SearchKeyword::Has => Self::Has,
            sdk::SearchKeyword::Mentions => Self::Mentions,
            sdk::SearchKeyword::Before => Self::Before,
            sdk::SearchKeyword::After => Self::After,
            sdk::SearchKeyword::During => Self::During,
        }
    }
}
impl From<FfiSearchKeyword> for sdk::SearchKeyword {
    fn from(value: FfiSearchKeyword) -> Self {
        match value {
            FfiSearchKeyword::From => Self::From,
            FfiSearchKeyword::In => Self::In,
            FfiSearchKeyword::Has => Self::Has,
            FfiSearchKeyword::Mentions => Self::Mentions,
            FfiSearchKeyword::Before => Self::Before,
            FfiSearchKeyword::After => Self::After,
            FfiSearchKeyword::During => Self::During,
        }
    }
}
/// The filters a search over `scope` offers to type, in a list's order, the dates last; a direct
/// conversation offers no `in:` or `mentions:`. Beside the `settled` filters, one entry per filter,
/// only those that the search still takes.
#[uniffi::export(default(settled = []))]
#[must_use]
#[allow(
    clippy::needless_pass_by_value,
    reason = "UniFFI hands exported functions owned values."
)]
pub fn search_offered_filters(
    scope: FfiSearchScope,
    settled: Vec<FfiSearchKeyword>,
) -> Vec<FfiSearchKeyword> {
    let in_direct = matches!(scope, FfiSearchScope::Direct { .. });
    let settled: Vec<_> = settled.into_iter().map(Into::into).collect();
    sdk::SearchKeyword::offered(in_direct, &settled)
        .into_iter()
        .map(Into::into)
        .collect()
}
