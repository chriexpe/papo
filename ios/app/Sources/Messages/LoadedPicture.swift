//! Loads a picture of an account and says how that goes. How it looks is the caller's.

import PapoFFI
import PapoModel
import SwiftUI

enum PicturePhase {
    case loading
    case shown(UIImage)
    case failed(retry: () -> Void)
}

struct LoadedPicture<Content: View>: View {
    /// The same picture in better and better versions. A better one takes the place of the one
    /// before it once it is there; if it never comes, that one stays.
    let requests: [Pictures.Request]
    let account: OpenAccount
    @ViewBuilder let content: (PicturePhase) -> Content

    @Environment(AppModel.self) private var model
    @State private var loaded: (requests: [Pictures.Request], version: Version)?
    @State private var failed: [Pictures.Request]?
    @State private var tries = 0

    var body: some View {
        // A stack, because the content of each phase would get a task of its own, and a failure
        // would start the next try.
        ZStack { content(phase) }
            // Again once there is a connection: until then only a saved picture can be had.
            .task(
                id: Attempt(
                    requests: requests, isOnline: account.facts.connection == .online, number: tries
                )
            ) {
                await load()
            }
    }

    private struct Version {
        /// Its place in `requests`.
        let index: Int
        let image: UIImage
    }

    private struct Attempt: Equatable {
        let requests: [Pictures.Request]
        let isOnline: Bool
        let number: Int
    }

    private var phase: PicturePhase {
        if let version {
            .shown(version.image)
        } else if failed == requests, !requests.isEmpty {
            .failed { tries += 1 }
        } else {
            .loading
        }
    }

    /// The best one there is. Never the picture of earlier requests: a view is used again for
    /// something else.
    private var version: Version? {
        if let loaded, loaded.requests == requests { return loaded.version }
        return requests.indices.reversed().lazy.compactMap { index in
            model.pictures.decoded(requests[index]).map { Version(index: index, image: $0) }
        }.first
    }

    private func load() async {
        failed = nil
        // Kept here, because what was drawn lately may be dropped while it still shows.
        if let version { loaded = (requests, version) }
        // Only better ones: this also runs when a connection comes or goes.
        for index in ((version?.index ?? -1) + 1)..<requests.count {
            let image = await model.pictures.picture(requests[index], from: account.session)
            if Task.isCancelled { return }
            if let image { loaded = (requests, Version(index: index, image: image)) }
        }
        if version == nil { failed = requests }
    }
}

extension OpenAccount {
    /// Versions of the same picture, which has this `size`, no larger than they are drawn.
    func requests(
        for sources: [FfiMediaSource], of size: FfiMediaSize, in box: PictureBox, scale: CGFloat
    ) -> [Pictures.Request] {
        sources.map { source in
            Pictures.Request(
                account: id, source: source, revision: pictureChanges.revision(of: source),
                maxPixels: box.longerSide(of: size, scale: scale))
        }
    }

    /// Those that show an attached picture sharply in `box`.
    func requests(
        for picture: FfiAttachment, in box: PictureBox, scale: CGFloat
    ) -> [Pictures.Request] {
        requests(
            for: picture.pictures(in: box, scale: scale), of: picture.mediaSize, in: box,
            scale: scale)
    }
}
