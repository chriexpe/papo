//! The ways to the recovery form: from Welcome, from the sign-in of a server, and from a link that
//! opened the app.

struct RecoveryRequest: Equatable {
    /// As it was opened. The page takes it out of here at once.
    var link = ""
    /// The ID of the server that the person is signing in to.
    var server: String?
}

extension AppModel {
    /// Opens the form over Chats, where the person signs in afterwards.
    func recover(link: String = "", server: String? = nil) {
        recoveryRequest = RecoveryRequest(link: link, server: server)
        navigation.open(.recovery, over: .chats)
    }
}
