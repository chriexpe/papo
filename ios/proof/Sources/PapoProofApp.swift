//! The proof app's one screen: each step as it ends, then the verdict. A test instrument, not a
//! design for Papo on iOS.

import SwiftUI

@main
struct PapoProofApp: App {
    var body: some Scene {
        WindowGroup { ProofScreen() }
    }
}

private struct ProofScreen: View {
    @State private var steps: [ProofStep] = []
    @State private var verdict: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(steps) { step in
                        Label {
                            VStack(alignment: .leading) {
                                Text(step.name)
                                Text(step.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: step.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(step.passed ? .green : .red)
                        }
                    }
                } footer: {
                    Text(verdict ?? "Running…")
                }
            }
            .navigationTitle("Papo iOS proof")
        }
        .task { await prove() }
    }

    private func prove() async {
        let report = await ProofRun { step in
            await MainActor.run { steps.append(step) }
        }.run()
        verdict = report.passed ? "All steps passed." : "Stopped at the failed step."
        do {
            // The screen shows the verdict before the script that waits for the file takes its
            // picture.
            try await Task.sleep(for: .seconds(1))
            try report.save()
        } catch {
            verdict = "The result could not be saved."
        }
    }
}
