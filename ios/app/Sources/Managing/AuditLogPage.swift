//! What people did on a server, a day at a time, narrowed by a person and by the chips under them.

import PapoFFI
import PapoModel
import SwiftUI

struct AuditLogPage: View {
    let account: OpenAccount

    @State private var log: AuditLog
    @FocusState private var isTyping: Bool

    init(account: OpenAccount) {
        self.account = account
        _log = State(initialValue: AuditLog(account))
    }

    private struct Attempt: Equatable {
        let question: FfiAuditFilter
        let isOnline: Bool
    }

    var body: some View {
        let days = log.days
        let names = AuditNames(account)
        SettingsPage(name: ManagingPage.auditLog.name) {
            Section {
                person.bareRow()
                AuditChips(log: log, account: account).bareRow()
            }
            .listRowSeparator(.hidden)
            ForEach(days) { day in
                Section {
                    ForEach(day.entries) { entry in
                        AuditEntryRow(entry: entry, names: names, narrow: log.narrow)
                            .settingsRow()
                    }
                } header: {
                    Text(verbatim: DayLabel(day: day.day, now: .now).words)
                }
            }
            if days.isEmpty { Section { nothing.settingsRow() } }
            if log.hasMore { Section { more.settingsRow() } }
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await log.read() }
        .task(
            id: Attempt(question: log.question, isOnline: account.facts.connection == .online)
        ) { await log.readUnlessKnown() }
        .task { await log.followPerson() }
    }

    private var person: some View {
        PickerSearchField(
            prompt: "Name, @username or ID", query: $log.person, isFocused: $isTyping,
            identifier: "audit-person"
        ) {}
    }

    @ViewBuilder private var nothing: some View {
        switch log.reading {
        case .unread:
            ProgressView().frame(maxWidth: .infinity)
        case .failed:
            FeedbackLineView(
                line: FeedbackLine(text: "Couldn’t load the audit log.", action: .tryAgain)
            ) { Task { await log.read() } }
            .buttonStyle(.borderless)
        case .read:
            Group {
                if !log.isNarrowed {
                    Text("No activity yet")
                } else if log.hasMore {
                    // Those that the server still has may match.
                    Text("No activity matches these filters in these records.")
                } else {
                    Text("No activity matches these filters.")
                }
            }
            .foregroundStyle(Color.papoMuted)
            .accessibilityIdentifier("no-activity")
        }
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Task { await log.readOn() }
            } label: {
                HStack {
                    Group {
                        if log.filter.oldestFirst {
                            Text("Load later activity")
                        } else {
                            Text("Load older activity")
                        }
                    }
                    .foregroundStyle(Color.papoLink)
                    Spacer(minLength: 0)
                    if log.isReadingOn { ProgressView() }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(log.isReadingOn)
            .accessibilityIdentifier("audit-more")
            if log.failedToReadOn {
                FeedbackLineView(line: FeedbackLine(text: "Couldn’t load the audit log."))
            }
        }
    }
}
