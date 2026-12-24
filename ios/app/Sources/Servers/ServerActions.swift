//! What the server menu and its questions do. A failure goes to the pill at the top: the menu
//! has closed by then, and the server may have left the screen.

import PapoFFI
import PapoModel
import SwiftUI

extension AppModel {
    func show(serverId: String) {
        shown.show(serverId)
        navigation.place = .chats
    }

    /// Makes the account the one that its server shows.
    func show(_ account: FfiSavedAccount) {
        guard !account.active else { return }
        Task {
            do {
                try await client.setActiveAccount(
                    serverId: account.id.serverId, account: account.id)
            } catch {
                outcomes.report(String(localized: "Couldn’t switch account."))
            }
        }
    }

    func markAllAsRead(_ account: OpenAccount) {
        Task {
            do {
                _ = try await account.session.markAllRead()
            } catch {
                outcomes.report(String(localized: "Couldn’t mark them as read.")) {
                    self.markAllAsRead(account)
                }
            }
        }
    }

    func copyAddress(of server: FfiSavedServer) {
        UIPasteboard.general.string = server.address
        outcomes.confirm(String(localized: "Copied address"))
    }

    /// Lands on Servers: the server may have nobody signed in any more.
    func signOut(_ account: FfiSavedAccount) {
        navigation.place = .servers
        Task {
            do throws(LeavingProblem) {
                try await client.signOut(account.id)
            } catch .failed {
                outcomes.report(String(localized: "Couldn’t sign out.")) { self.signOut(account) }
            } catch {
                reportUnfinished()
            }
        }
    }

    func remove(_ server: FfiSavedServer) {
        Task {
            do throws(LeavingProblem) {
                try await client.removeSaved(serverId: server.id)
            } catch .failed {
                outcomes.report(String(localized: "Couldn’t remove the server.")) {
                    self.remove(server)
                }
            } catch {
                reportUnfinished()
            }
        }
    }

    private func reportUnfinished() {
        let text = String(
            localized:
                "Couldn’t delete everything from this device. Papo tries again when it starts.")
        outcomes.report(text) {
            Task {
                do {
                    try await self.client.finishLeaving()
                } catch {
                    self.reportUnfinished()
                }
            }
        }
    }
}
