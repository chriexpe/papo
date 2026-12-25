import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct AddingServerTests {
    /// Adding a server to a client that has two.
    private func withAdding(
        body: @MainActor (AddingServer, [FfiSavedServer]) async throws -> Void
    ) async throws {
        try await withProof { proof in
            let client = try proof.client()
            try await body(
                AddingServer(client: client), client.observeServers().snapshot().servers)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMistakeIsNamedOnceTheAddressIsLeftOrSent() async throws {
        try await withAdding { adding, saved in
            #expect(adding.isEmpty && adding.line(isEditing: false) == nil)
            adding.typed = "ftp://papo.example"
            #expect(adding.line(isEditing: true) == nil)
            #expect(adding.line(isEditing: false) == .address(.scheme))

            #expect(await adding.connect(saved: saved) == nil)
            #expect(adding.line(isEditing: true) == .address(.scheme))
            adding.typed = "http://papo.example"
            #expect(adding.line(isEditing: true) == nil, "it is typed again")
            #expect(adding.line(isEditing: false) == .unencrypted)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSavedServerIsNotAddedTwice() async throws {
        try await withAdding { adding, saved in
            let known = try #require(saved.first)
            adding.typed = known.address + "/"
            #expect(await adding.connect(saved: saved) == nil)
            #expect(adding.line(isEditing: true) == .alreadyAdded(known))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatDoesNotAnswerIsSaidUntilTheAddressChanges() async throws {
        try await withAdding { adding, saved in
            adding.typed = "http://127.0.0.1:9"
            #expect(await adding.connect(saved: saved) == nil)
            #expect(adding.line(isEditing: true) == .failed(.unreachable))
            #expect(!adding.isBusy)
            adding.typed = "http://127.0.0.1:99"
            #expect(adding.line(isEditing: true) == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerIsNotShownForAnAddressTypedSince() async throws {
        try await withAdding { adding, saved in
            adding.typed = "http://127.0.0.1:9"
            // Runs at once until it waits for the answer, which cannot be taken in before this test
            // waits as well.
            let connecting = Task.immediate { await adding.connect(saved: saved) }
            #expect(adding.isBusy)
            adding.typed = "https://papo.example"
            #expect(await connecting.value == nil)
            #expect(adding.line(isEditing: true) == nil)
        }
    }
}
