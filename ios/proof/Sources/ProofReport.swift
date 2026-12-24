//! What the proof found, for the screen and for `proof.json`. It carries counts and step names
//! only, never an address, a name or a message.

import Foundation

struct ProofStep: Codable, Identifiable, Sendable {
    let name: String
    let passed: Bool
    let detail: String

    var id: String { name }
}

struct ProofReport: Codable, Sendable {
    /// Every step ran and passed.
    let passed: Bool
    let steps: [ProofStep]

    /// Writes `proof.json` to the app's Documents folder in one move, so a reader never sees half
    /// of it. `scripts/papo-ios-proof.sh` waits for the file.
    func save() throws {
        let documents = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(
            to: documents.appendingPathComponent("proof.json"), options: .atomic)
    }
}
