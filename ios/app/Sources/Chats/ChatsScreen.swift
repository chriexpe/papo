//! Chats: the shown server's channels, or what stands between the person and them.

import PapoFFI
import PapoModel
import SwiftUI

struct ChatsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var standing: AccountStanding?
    /// What `standing` is about.
    @State private var followed: Subject?
    @State private var sheet: ServerSheet?
    @State private var people: PeopleShown?

    var body: some View {
        // One view whatever is in it, so that a change of content closes no sheet.
        ZStack { content }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .serverSheet($sheet)
            .peoplePanel($people)
            .task(id: subject) { await followStanding() }
    }

    @ViewBuilder private var content: some View {
        switch model.shown.content(open: model.open, standing: standing) {
        case .loading:
            Color.clear.screenGround(.sidebar)
        case .noServer:
            AddServerForm(welcomes: true) { model.shown.show($0) }
                .screenGround(.sidebar)
        case .signIn(let server, let account):
            SignInForm(server: server, account: account)
                .screenGround(.sidebar)
        case .connecting(let server, let account):
            PlaceScreen {
                ServerTitle(face: model.face(of: server), sheet: $sheet)
            } content: {
                // Refused only while the SDK is asking already.
                Reconnecting { try? model.client.reconnectAccount(account: account) }
            }
        case .channels(let server, let account):
            PlaceList {
                ServerTitle(face: model.face(of: server), sheet: $sheet)
            } content: {
                Channels(account: account) { people = $0 }
            }
            // Another account's list starts at its top.
            .id(account.id)
        }
    }

    /// Whose standing it is about. Another session starts without what the last one ended with.
    private struct Subject: Equatable {
        let account: FfiAccountId?
        let session: FfiSession?

        static func == (one: Subject, other: Subject) -> Bool {
            one.account == other.account && one.session === other.session
        }
    }

    private var subject: Subject {
        Subject(account: model.shown.account?.id, session: model.shown.session)
    }

    /// Starts again when the person comes back from another place, with the same standing: a new one
    /// would take a try to sign in that got no answer for an account that is on its way.
    private func followStanding() async {
        if followed != subject {
            followed = subject
            standing = subject.account.map { AccountStanding(client: model.client, account: $0) }
        }
        guard let standing else { return }
        await model.keepFollowing { try await standing.follow() }
    }
}
