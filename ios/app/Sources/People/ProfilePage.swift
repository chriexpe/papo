//! Someone's profile inside the panel: who they are, what can be done, and what they say about
//! themselves.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfilePage: View {
    private let account: OpenAccount
    private let userId: String
    /// Whether their direct conversation is under the panel already.
    private let isTalking: Bool
    private let close: () -> Void

    @State private var profile: PersonProfile

    init(account: OpenAccount, userId: String, isTalking: Bool, close: @escaping () -> Void) {
        self.account = account
        self.userId = userId
        self.isTalking = isTalking
        self.close = close
        _profile = State(
            initialValue: PersonProfile(session: account.session, userId: userId))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProfileCard(userId: userId, facts: profile.facts, account: account)
                    .padding(.bottom, 14)
                if let username = account.people[userId]?.username {
                    ProfileActions(
                        account: account, userId: userId, username: username,
                        canTalk: !isTalking && userId != account.id.userId, close: close)
                }
                if profile.hasFailed {
                    FeedbackLineView(
                        line: FeedbackLine(
                            text: "Couldn’t load the whole profile.", action: .tryAgain),
                        tryAgain: profile.retry
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 20)
                }
                ProfileFacts(
                    roles: account.people[userId]?.namedRoles ?? [], facts: profile.facts)
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .task { await profile.stay() }
    }
}
