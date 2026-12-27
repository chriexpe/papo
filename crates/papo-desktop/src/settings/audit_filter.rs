//! Server settings › Audit log's filter chips: Deleted messages, Type,
//! Channel, Date and Order, which of them are set, and the names of their choices.
//!
//! What a filter reads and keeps is `papo-sdk-ui`'s, the same on every client. Type and the
//! person are matched here when the page draws, so changing them reads nothing again. Reading
//! is `shell/server_settings_audit.rs`', the chips' look `settings/audit_view.rs`'.

use papo_sdk_ui::AuditFamily;
pub(crate) use papo_sdk_ui::{AuditFilter, AuditPeriod};

use crate::strings;

/// One of the filter chips.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) enum AuditChip {
    Deleted,
    Type,
    Channel,
    Date,
    Order,
    Clear,
}

/// Whether any chip of `filter` is set (Clear filters shows then).
pub(crate) fn is_any_set(filter: AuditFilter) -> bool {
    filter != AuditFilter::default()
}

/// Whether `chip` is away from its default in `filter` (it is highlighted then).
pub(crate) fn is_set(filter: AuditFilter, chip: AuditChip) -> bool {
    match chip {
        AuditChip::Deleted => filter.deleted,
        AuditChip::Type => filter.family.is_some(),
        AuditChip::Channel => filter.channel.is_some(),
        AuditChip::Date => filter.period != AuditPeriod::Any,
        AuditChip::Order => filter.oldest_first,
        AuditChip::Clear => false,
    }
}

/// A family as the Type menu names it.
pub(crate) fn family_name(family: AuditFamily) -> &'static str {
    match family {
        AuditFamily::Messages => strings::server_audit_type_messages(),
        AuditFamily::Channels => strings::server_audit_type_channels(),
        AuditFamily::Roles => strings::server_audit_type_roles(),
        AuditFamily::Members => strings::server_audit_type_members(),
        AuditFamily::Server => strings::server_audit_type_server(),
    }
}

/// A period as the Date menu names it.
pub(crate) fn period_name(period: AuditPeriod) -> &'static str {
    match period {
        AuditPeriod::Any => strings::server_audit_date_any(),
        AuditPeriod::Today => strings::server_audit_date_today(),
        AuditPeriod::Week => strings::server_audit_date_week(),
        AuditPeriod::Month => strings::server_audit_date_month(),
    }
}

#[cfg(test)]
mod tests {
    use super::{AuditChip, AuditFilter, is_any_set, is_set};

    #[test]
    fn a_chosen_type_sets_its_chip_and_no_other() {
        let typed = AuditFilter {
            family: Some(papo_sdk_ui::AuditFamily::Roles),
            ..AuditFilter::default()
        };
        assert!(is_any_set(typed) && is_set(typed, AuditChip::Type));
        assert!(!is_set(typed, AuditChip::Channel));
        assert!(!is_any_set(AuditFilter::default()));
    }
}
