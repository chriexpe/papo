//! The people of the call while somebody shows something: their pictures in the places that `CallStage`
//! gives them, and those without a place as faces under them.

import PapoFFI
import PapoModel
import SwiftUI

struct CallStageView: View {
    let account: OpenAccount
    let place: CallPlace
    let stage: CallStage
    /// How wide what stands beside the faces is, at the end of their row.
    var besideFaces: CGFloat = 0
    /// Opens the panel about one person.
    let open: (FfiCallPerson) -> Void
    /// Has the picture alone on the screen.
    let showAlone: (FfiTileKey) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var showsPeople = false

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                ForEach(stage.places) { tile in
                    CallTile(
                        place: tile, isLarge: tile.id == stage.spotlit, account: account,
                        press: { withAnimation(.callMotion) { stage.press(tile.id) } },
                        open: { open(tile.person) }, showAlone: { showAlone(tile.id) }
                    )
                    .frame(width: tile.frame.width, height: tile.frame.height)
                    .offset(x: tile.frame.minX, y: tile.frame.minY)
                    .transition(.opacity)
                }
                if !stage.faces.isEmpty {
                    CallFaces(people: stage.faces, account: account, open: open) {
                        showsPeople = true
                    }
                    .frame(
                        width: max(0, room.size.width - besideFaces), height: CallStage.facesHeight
                    )
                    .offset(y: room.size.height - CallStage.facesHeight)
                }
            }
            .animation(.callMotion, value: stage.places.map(\.frame))
            .onChange(of: facts(in: room.size), initial: true) { _, facts in stage.arrange(facts) }
        }
        .onChange(of: shown, initial: true) { _, shown in
            model.call.videos.show(shown, in: stage)
        }
        .onDisappear { model.call.videos.show([], in: stage) }
        .sheet(isPresented: $showsPeople) {
            CallPeoplePanel(account: account, place: place) { showsPeople = false }
        }
    }

    private func facts(in room: CGSize) -> CallStage.Facts {
        CallStage.Facts(
            people: model.call.people.people, videos: model.call.videos,
            shapes: model.callPictures.shapes, room: room, keepsFacesRow: besideFaces > 0,
            received: CallPictures.received)
    }

    /// Nobody looks while the app is in the background.
    private var shown: [FfiTileKey] { phase == .background ? [] : stage.places.map(\.id) }
}

/// Whoever has no place, on one line. The last of too many says how many more there are, and leads to
/// all of them.
private struct CallFaces: View {
    let people: [FfiCallPerson]
    let account: OpenAccount
    let open: (FfiCallPerson) -> Void
    let openAll: () -> Void

    private static let side: CGFloat = 32

    var body: some View {
        GeometryReader { room in
            let fitting = max(1, Int(room.size.width / 44))
            let count = people.count > fitting ? fitting - 1 : people.count
            HStack(spacing: 0) {
                ForEach(people.prefix(count), id: \.userId) { face($0) }
                if count < people.count { more(people.count - count) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Others in the call, \(people.count)")
    }

    private func face(_ person: FfiCallPerson) -> some View {
        Button {
            open(person)
        } label: {
            CallFace(person: person, size: Self.side, account: account)
                .overlay(alignment: .bottomTrailing) {
                    if let off = person.audio.offIcon { CallBadge(icon: off, side: 16) }
                }
                .overlay(alignment: .topTrailing) {
                    // Their camera waits for a place.
                    if person.showsCamera { CallBadge(icon: "camera", side: 16, colour: .primary) }
                }
                .frame(width: 44, height: CallStage.facesHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: person.spoken))
        .accessibilityIdentifier("call-face")
    }

    private func more(_ count: Int) -> some View {
        Button(action: openAll) {
            Text(verbatim: "+\(count)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .frame(width: Self.side, height: Self.side)
                .background(
                    Color.papoTile,
                    in: .rect(
                        cornerRadius: Tile.cornerRadius(ofSize: Self.side), style: .continuous)
                )
                .frame(width: 44, height: CallStage.facesHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) more, opens the people list")
        .accessibilityIdentifier("call-more-people")
    }
}

/// What somebody turned off or shows, in the corner of their picture.
struct CallBadge: View {
    let icon: String
    let side: CGFloat
    var colour = Color.papoDangerText

    var body: some View {
        Image(decorative: icon)
            .resizable()
            .frame(width: side * 2 / 3, height: side * 2 / 3)
            .foregroundStyle(colour)
            .frame(width: side, height: side)
            .background(Color.papoTile, in: .circle)
            .offset(x: side / 4, y: side / 4)
    }
}
