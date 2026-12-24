//! The photo button and the field. A tap picks photos; holding the button offers the other sources in
//! a menu above the composer.

import PhotosUI
import SwiftUI

struct Composer: View {
    let channel: Channel
    @Binding var draft: String
    var typing: FocusState<Bool>.Binding

    @State private var picking = false
    @State private var picked: [PhotosPickerItem] = []

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            attach
            HStack(alignment: .bottom, spacing: 0) {
                TextField("Message #\(channel.name)", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused(typing)
                    .padding(.vertical, 13)
                    .accessibilityIdentifier("message")
                IconButton("smile", "Emoji").frame(height: 48)
                IconButton("gif", "GIF").frame(height: 48)
                IconButton("mic", "Record a voice message").frame(height: 48)
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24, style: .continuous))
        }
        .menusOpenPastThis()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .photosPicker(isPresented: $picking, selection: $picked)
    }

    private var attach: some View {
        MenuButton(name: "Photos and videos", past: .top, menu: sources, tap: pickPhotos) {
            Image("image")
                .frame(width: 48, height: 48)
                .glassEffect(.regular, in: .circle)
        }
    }

    private func pickPhotos() { picking = true }

    private func sources() -> UIMenu {
        UIMenu(children: [
            UIAction(title: "File", image: UIImage(named: "file")) { _ in },
            UIAction(title: "Camera", image: UIImage(named: "camera")) { _ in },
            UIAction(title: "Photos and videos", image: UIImage(named: "image")) { _ in
                pickPhotos()
            },
            UIAction(title: "Embed", image: UIImage(named: "link")) { _ in },
        ])
    }
}
