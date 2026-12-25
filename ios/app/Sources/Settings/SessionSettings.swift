//! Where the account is signed in, and ending that. The server says neither which device a session is
//! on nor which one is this iPhone, and the page says so.

import PapoModel
import SwiftUI

struct SessionSettings: View {
    let account: OpenAccount

    @State private var sessions: ActiveSessions
    /// The one that the person is asked about.
    @State private var chosen: ActiveSessions.Session?

    init(account: OpenAccount) {
        self.account = account
        _sessions = State(initialValue: ActiveSessions(session: account.session))
    }

    var body: some View {
        SettingsPage(name: SettingsPlace.sessions.name) {
            Section {
                if sessions.sessions == nil, sessions.isReading {
                    ProgressView().frame(maxWidth: .infinity).settingsRow()
                }
            } footer: {
                Text(
                    "The server doesn’t say which device a session is on, or which one is this iPhone."
                )
            }
            ForEach(sessions.sessions ?? []) { session in
                Section { rows(session) }
            }
            Section { refresh }
        }
        .sheet(item: $chosen) { session in
            Confirmation(
                question: String(localized: "End this session?"),
                detail: String(
                    localized:
                        "The device that uses it has to sign in again. It may be this iPhone."),
                action: "End session"
            ) {
                end(session)
            } subject: {
                SessionFacts(session: session)
            }
        }
        // Again once there is a connection: without one there is no answer.
        .task(id: isOnline) {
            if isOnline || sessions.sessions == nil { await sessions.read() }
        }
    }

    private var isOnline: Bool { account.facts.connection == .online }

    @ViewBuilder private func rows(_ session: ActiveSessions.Session) -> some View {
        SessionFacts(session: session)
            .accessibilityElement(children: .combine)
            .settingsRow()
            .accessibilityIdentifier("session")
        VStack(alignment: .leading, spacing: 0) {
            Button {
                chosen = session
            } label: {
                HStack {
                    Text("End session").foregroundStyle(Color.papoDangerText)
                    Spacer(minLength: 0)
                    if sessions.isEnding(session.id) { ProgressView() }
                }
            }
            .disabled(sessions.isEnding(session.id))
            .accessibilityLabel("End session …\(session.mark)")
            .accessibilityIdentifier("end-session")
            if sessions.problem == .notEnded(session.id) {
                FeedbackLineView(line: FeedbackLine(text: "Couldn’t end the session."))
            }
        }
        .settingsRow()
    }

    private var refresh: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Task { await sessions.read() }
            } label: {
                HStack {
                    Text("Refresh sessions").foregroundStyle(Color.papoLink)
                    Spacer(minLength: 0)
                    if sessions.sessions != nil, sessions.isReading { ProgressView() }
                }
            }
            .disabled(sessions.isReading)
            .accessibilityIdentifier("refresh-sessions")
            if sessions.problem == .notRead {
                FeedbackLineView(line: FeedbackLine(text: "Couldn’t load the sessions."))
            }
        }
        .settingsRow()
    }

    /// Goes on when the page closes. One that does not end is still in the list then.
    private func end(_ session: ActiveSessions.Session) {
        Task {
            await sessions.end(session.id)
            let isOver = sessions.sessions?.contains { $0.id == session.id } == false
            if isOver { speak(String(localized: "Session ended")) }
        }
    }
}

/// Everything that is known of a session.
private struct SessionFacts: View {
    let session: ActiveSessions.Session

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Session …\(session.mark)")
            Group {
                if let start = session.start {
                    Text("Created \(start.formatted(date: .abbreviated, time: .shortened))")
                }
                if let end = session.end {
                    Text("Expires \(end.formatted(date: .abbreviated, time: .shortened))")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Color.papoMuted)
        }
    }
}
