//! The panel in which a new emoji gets its name, after its picture was chosen.

import PapoFFI
import PapoModel
import SwiftUI

struct EmojiNamePanel: View {
    let picture: PictureEditing.Opened
    let emojis: CustomEmojis
    /// Gets a name that the server can take.
    let save: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    /// Somebody wanted to save it like this.
    @State private var wasTried = false
    @FocusState private var isTyping: Bool

    private static let side: CGFloat = 72

    var body: some View {
        Panel(title: "New emoji") {
            FormColumn {
                sample
                FormField(name: "Emoji name") {
                    isTyping = true
                } input: {
                    // How people write it in a message.
                    Text(verbatim: ":").foregroundStyle(Color.papoMuted).accessibilityHidden(true)
                    TextField("Emoji name", text: $typed, prompt: Text("name_like_this"))
                        .accessibilityLabel(Text("Emoji name"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit(apply)
                        .accessibilityIdentifier("emoji-name")
                    Text(verbatim: ":").foregroundStyle(Color.papoMuted).accessibilityHidden(true)
                }
                if let problem = shownProblem {
                    FeedbackLineView(line: FeedbackLine(text: problem.words))
                }
                Text("The name can’t be changed later.")
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
                MainButton(name: "Add emoji", isBusy: false, action: apply)
                    .accessibilityIdentifier("save-emoji")
            }
        }
        .onAppear { isTyping = true }
        .onChange(of: typed) {
            typed = typed.limited(to: .emojiName)
            wasTried = false
        }
    }

    private var sample: some View {
        Group {
            if picture.staysWhole {
                Image(uiImage: picture.image).resizable().scaledToFit()
            } else {
                PlacedPicture(image: picture.image, crop: picture.crop, frameWidth: Self.side)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipped()
        .accessibilityHidden(true)
    }

    private var problem: FfiEmojiNameProblem? { emojis.problem(ofNew: typed) }

    /// Nobody is told that they have not begun yet.
    private var shownProblem: FfiEmojiNameProblem? {
        problem == .empty && !wasTried ? nil : problem
    }

    private func apply() {
        guard problem == nil else {
            wasTried = true
            isTyping = true
            return
        }
        save(typed.trimmingCharacters(in: .whitespaces))
        dismiss()
    }
}
