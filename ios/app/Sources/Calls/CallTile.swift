//! One place on the page of a call: somebody's camera or their screen, or their picture while the camera
//! is off, with who it is.

import PapoFFI
import PapoModel
import SwiftUI

struct CallTile: View {
    let place: CallStage.Place
    /// All the others are small beside it.
    let isLarge: Bool
    let account: OpenAccount
    /// Makes it the large one, or all alike again.
    let press: () -> Void
    /// Opens the panel about the person.
    let open: () -> Void
    /// Has the picture alone on the screen.
    let showAlone: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    private static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        ZStack {
            if let picture {
                CallPictureView(picture: picture)
                    .scaleEffect(x: isMirrored ? -1 : 1)
                    .opacity(picture.isStuck ? 0.45 : 1)
                    .task(id: phase == .background) {
                        // None comes there.
                        if phase != .background { await picture.watch() }
                    }
            }
            if !hasPicture { face }
            if let news { CallChip(words: news.words, colour: news.colour) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(hasPicture ? .black : Color.papoTile)
        .overlay(alignment: .bottomLeading) { name }
        .clipShape(Self.shape)
        .overlay {
            if person.isTalking {
                Self.shape.strokeBorder(Color.papoAvailable, lineWidth: 2)
            }
        }
        .contentShape(Self.shape)
        .onTapGesture(perform: press)
        .onLongPressGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityAddTraits(isLarge ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(isLarge ? "Show everyone" : "Show large")
        .accessibilityAction(named: "View profile and volume", open)
        .accessibilityIdentifier("call-tile")
        .overlay(alignment: .topTrailing) {
            if isLarge {
                HStack(spacing: -8) {
                    CallPinButton(tile: place.id)
                    Button(action: showAlone) { CallChipButtonFace(icon: "fullscreen") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Full screen")
                        .accessibilityIdentifier("call-fullscreen")
                }
            }
        }
    }

    private var person: FfiCallPerson { place.person }

    private var isScreen: Bool { place.id.kind == .screen }

    private var picture: CallPicture? { model.callPictures[place.id] }

    private var hasPicture: Bool { picture?.size != nil }

    /// As in a mirror, for the person alone.
    private var isMirrored: Bool {
        person.isYou && model.call.settings?.cameraFacing != .back
    }

    private var face: some View {
        CallTileFace(person: person, height: place.frame.height, account: account)
    }

    // MARK: Words

    private var spoken: String {
        isScreen
            ? String(localized: "\(person.shownName) is sharing a screen.") : person.spoken
    }

    /// What there is to say about the picture itself.
    private var news: (words: String, colour: Color)? {
        if person.isYou {
            switch model.call.cameraTransmission {
            case .starting where !hasPicture:
                return (String(localized: "Starting your camera…"), .white)
            case .suspendedForBandwidth:
                return (String(localized: "Video paused: weak connection"), .papoWarningText)
            default: return nil
            }
        }
        guard picture?.isStuck == true else { return nil }
        return (FfiCallTrouble.weak.words, FfiCallTrouble.weak.colour)
    }

    /// Nothing covers the face in a low one.
    @ViewBuilder private var name: some View {
        if place.frame.height >= 80 || isScreen {
            CallChip(
                words: place.id.words(for: person),
                icon: isScreen ? "screen-share" : person.audio.offIcon,
                iconColour: isScreen ? .white : .papoDangerText,
                isSmall: place.frame.height < 140 && !isScreen
            )
            .padding(6)
        } else if let off = person.audio.offIcon {
            CallBadge(icon: off, side: 18).offset(x: -2, y: -6)
        }
    }
}

/// Their own picture in the middle, while no other shows.
private struct CallTileFace: View {
    let person: FfiCallPerson
    let height: CGFloat
    let account: OpenAccount

    var body: some View {
        Tile(
            name: person.nameOfPicture, size: max(24, (height * 0.38).rounded()),
            picture: .userAvatar(user: person.userId), account: account)
    }
}

/// Keeps the large one where it is, whoever talks.
private struct CallPinButton: View {
    let tile: FfiTileKey

    @Environment(AppModel.self) private var model

    var body: some View {
        let isPinned = model.call.videos.pinned == tile
        Button {
            model.call.videos.pin(isPinned ? nil : tile)
        } label: {
            CallChipButtonFace(icon: "pin", isOn: isPinned)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPinned ? "Unpin" : "Keep large")
        .accessibilityIdentifier("call-pin")
    }
}
