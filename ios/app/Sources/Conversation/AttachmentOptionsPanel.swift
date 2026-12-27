//! The panel "Attachment options": what a file is called, whether it is covered, whether its metadata
//! goes with it, and the way to the page that edits it. The file changes only with the button that
//! applies all of it.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentOptionsPanel: View {
    let file: DraftAttachment
    let composer: Composer

    @Environment(\.dismiss) private var dismiss
    @State private var options: AttachmentOptions
    /// Unknown until the SDK looked through the file.
    @State private var canRemoveMetadata = false
    /// Nil for what cannot be edited, and until the SDK looked through the file.
    @State private var cutting: AttachmentCutting?
    @State private var isEditing = false
    @FocusState private var isTyping: Bool

    init(file: DraftAttachment, composer: Composer) {
        self.file = file
        self.composer = composer
        _options = State(initialValue: file.options)
    }

    var body: some View {
        Panel(title: "Attachment options") {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    heading
                    name
                    switches
                    if let cutting { editButton(cutting) }
                    if file.preparation == .failed { failure }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .setsPanelHeight()
            .scrollBounceBehavior(.basedOnSize)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: apply)
                        .disabled(!options.hasName)
                        .accessibilityLabel("Apply")
                        .accessibilityIdentifier("apply-options")
                }
            }
        }
        .task { canRemoveMetadata = await composer.canRemoveMetadata(from: file) }
        .task { cutting = await composer.cutting(of: file) }
        .fullScreenCover(isPresented: $isEditing) { editor }
    }

    private func apply() {
        if case .film(let cutting) = cutting { options = cutting.possible(options) }
        composer.apply(options, to: file)
        dismiss()
    }

    private var heading: some View {
        HStack(spacing: 12) {
            AttachmentFace(file: file, composer: composer, options: options, pictureSide: 96)
                .frame(width: 64, height: 64)
                .background(Color.papoTile)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: options.name).font(.subheadline.weight(.medium)).lineLimit(2)
                if let size = file.size(with: options) {
                    Text(verbatim: size).font(.caption).foregroundStyle(Color.papoMuted)
                }
                if let result { Text(result).font(.caption).foregroundStyle(Color.papoMuted) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("options-file")
    }

    /// What making a film smaller did to it, or why nothing came of it.
    private var result: LocalizedStringResource? {
        guard options == file.options, let made = file.preparation?.file else { return nil }
        if let reason = made.whyNotSmaller {
            return switch reason {
            case .alreadyLean: "Not compacted: already efficient for its resolution"
            case .cantKeep: "Not compacted: it can’t be re-encoded without changing it"
            case .unavailable: "Not compacted: this iPhone can’t read it"
            case .failed: "Not compacted: that failed"
            case .tooLittleSaved, .unrecognized: "Not compacted: it wouldn’t get much smaller"
            }
        }
        let lowered = [
            made.sidePx.map { "\($0)p" },
            made.framesPerSecond.map {
                let frames = $0.formatted(.number.precision(.fractionLength(0...2)))
                return String(localized: "\(frames) fps")
            },
        ].compactMap(\.self)
        return lowered.isEmpty ? nil : "\(lowered.joined(separator: " · "))"
    }

    private var name: some View {
        FormField(name: "File name") {
            isTyping = !options.removesMetadata
        } input: {
            TextField("File name", text: $options.stem, prompt: Text(verbatim: ""))
                .accessibilityLabel(Text("File name"))
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isTyping)
                // Another name could tell again what goes with the metadata.
                .disabled(options.removesMetadata)
                .foregroundStyle(options.removesMetadata ? Color.papoMuted : .primary)
                .accessibilityIdentifier("file-name")
            Text(verbatim: options.ending).foregroundStyle(Color.papoMuted)
            IconButton("shuffle", "New random name") { options.drawName() }
                .accessibilityIdentifier("random-name")
                .padding(.trailing, -10)
        }
    }

    private var switches: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $options.isSpoiler) {
                SwitchWords(name: "Spoiler", detail: "Blurred until someone reveals it")
            }
            .accessibilityIdentifier("spoiler")
            if canRemoveMetadata || options.removesMetadata {
                Divider()
                Toggle(isOn: removesMetadata) {
                    SwitchWords(name: "Remove metadata", detail: whatIsLeft)
                }
                .accessibilityIdentifier("remove-metadata")
            }
        }
        .padding(.horizontal, 16)
        .background(Color.papoField, in: .rect(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder private var editor: some View {
        switch cutting {
        case .picture(let width, let height):
            AttachmentPictureEditor(
                file: file, composer: composer, widthPx: width, heightPx: height,
                cut: $options.pictureCut)
        case .sound(let grid):
            AttachmentSoundEditor(
                file: file, composer: composer, grid: grid, cut: $options.kept)
        case .film(let cutting):
            AttachmentFilmEditor(
                file: file, composer: composer, cutting: cutting, options: $options)
        case nil:
            EmptyView()
        }
    }

    /// The cut that the file has now, and not one that is only tried out here.
    private var failure: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(file.options.size == .original ? cutFailed : sizeFailed)
                .font(.footnote)
                .foregroundStyle(Color.papoDangerText)
                .padding(.horizontal, 16)
            HStack(spacing: 12) {
                if !file.isOversized {
                    failureButton(Text("Use original"), "use-original") {
                        options.keepWhole()
                        composer.apply(options, to: file)
                    }
                }
                failureButton(Text("Try again"), "prepare-again") { composer.prepareAgain(file) }
            }
        }
    }

    private var cutFailed: LocalizedStringResource { "This part couldn’t be cut out." }
    private var sizeFailed: LocalizedStringResource { "The video couldn’t be made smaller." }

    private func failureButton(
        _ name: Text, _ identifier: String, _ act: @escaping () -> Void
    ) -> some View {
        Button {
            act()
            dismiss()
        } label: {
            name.frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.plain)
        .background(Color.papoField, in: .capsule)
        .accessibilityIdentifier(identifier)
    }

    private func editButton(_ cutting: AttachmentCutting) -> some View {
        Button {
            isTyping = false
            isEditing = true
        } label: {
            HStack(spacing: 12) {
                switch cutting {
                case .picture:
                    Image(decorative: "crop")
                    Text("Edit image")
                case .sound:
                    Image(decorative: "cut")
                    Text("Trim audio")
                case .film:
                    Image(decorative: "cut")
                    Text("Edit video")
                }
                Spacer()
                Image(decorative: "chevron-right").foregroundStyle(Color.papoMuted)
            }
            .frame(minHeight: 52)
            .padding(.horizontal, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(Color.papoField, in: .rect(cornerRadius: 24, style: .continuous))
        .accessibilityIdentifier("edit-attachment")
    }

    private var removesMetadata: Binding<Bool> {
        Binding(
            get: { options.removesMetadata },
            set: { removes in
                isTyping = false
                options.removeMetadata(removes)
            })
    }

    private var whatIsLeft: LocalizedStringKey {
        switch file.kindByName {
        case .audio: "Only the sound, under a random name"
        case .video: "Only the video, under a random name"
        case .image, .gif, .file: "Only the picture, under a random name"
        }
    }
}

struct SwitchWords: View {
    let name: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            Text(detail).font(.caption).foregroundStyle(Color.papoMuted)
        }
        .padding(.vertical, 10)
    }
}
