//! A sound that someone attached. It is a file like any other until this iPhone says that it plays it,
//! which only the file itself can tell, and stays one where it does not.

import PapoFFI
import PapoModel
import SwiftUI

struct SoundAttachment: View {
    let attachment: FfiAttachment
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.playsMedia) private var playsMedia
    @State private var covers = PictureCovers()

    var body: some View {
        if covers.hide(attachment) {
            SoundRoom(name: attachment.fileName)
                .overlay {
                    PictureNote(
                        icon: "eye-off", words: attachment.coverWords, button: "Show media"
                    ) {
                        covers.lift(attachment)
                    }
                }
                .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
        } else if let id, case .plays(let lengthSeconds) = answer {
            SoundCard(
                sound: attachment, id: id, lengthSeconds: lengthSeconds, account: account)
        } else {
            FileCard(
                attachment: attachment, account: account, identifier: identifier,
                hasRoomOfPlayer: isAsking
            )
            // Again once there is a connection, without which the file may not come.
            .task(id: account.facts.connection == .online) {
                guard isAsking else { return }
                await model.sound.files.ask(about: attachment, of: account)
            }
        }
    }

    private var id: AttachmentID? { AttachmentID(attachment, of: account) }

    private var answer: SoundFiles.Answer? { id.flatMap { model.sound.files.answers[$0] } }

    /// Whether it may still turn into a player. Not where nobody can play it: a panel of pinned
    /// messages would load every sound in it.
    private var isAsking: Bool {
        playsMedia && attachment.isSoundToAskAbout && answer != .refused
    }

    /// Says why it is a file: a test has to know whether there still can be a player.
    private var identifier: String {
        if answer == .refused { return "sound-refused" }
        return isAsking ? "sound-asking" : "message-file"
    }
}
