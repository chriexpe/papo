//! What the rows have in common that ask a server to change something: they say under themselves when it
//! did not go through.

import PapoModel
import SwiftUI

struct ChangeRow<Change: SavableChange, Control: View>: View {
    let part: Change.Part
    let saving: ChangeSaving<Change>
    let account: OpenAccount
    /// Whether what seemed to have failed is so by now, for what only the page can tell.
    var isSettled: (Change) -> Bool = { _ in false }
    @ViewBuilder let control: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            control
            ChangeFailure(part: part, saving: saving, account: account, isSettled: isSettled)
        }
    }
}

/// What did not go through, if anything, and another attempt at it.
struct ChangeFailure<Change: SavableChange>: View {
    let part: Change.Part
    let saving: ChangeSaving<Change>
    let account: OpenAccount
    /// Whether what seemed to have failed is so by now, for what only the page can tell.
    var isSettled: (Change) -> Bool = { _ in false }

    @Environment(AppModel.self) private var model

    var body: some View {
        if let failed = saving.failure(of: part), !isSettled(failed.change),
            !failed.isSettled(for: account)
        {
            FeedbackLineView(
                line: FeedbackLine(
                    text: failed.problem, action: failed.mayTryAgain ? .tryAgain : nil)
            ) {
                saving.save(failed.change, of: account, in: model)
            }
            // Without it a tap anywhere on the row of a list would try again.
            .buttonStyle(.borderless)
        }
    }
}

/// What such a row shows of a part: its name, what it says now, and a mark at the end, which gives way
/// to the wait.
struct ChangeRowLabel: View {
    let name: String
    let line: String?
    let icon: String
    let isChanging: Bool

    var body: some View {
        HStack(spacing: 12) {
            SettingsLabel(name, line: line).lineLimit(3)
            Spacer(minLength: 0)
            ZStack {
                if isChanging {
                    ProgressView().accessibilityLabel("Saving…")
                } else {
                    Image(decorative: icon).foregroundStyle(Color.papoMuted)
                }
            }
            .frame(width: 24, height: 24)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// A switch or a menu of such a row, which stands where it was put, with the wait beside it.
struct AwaitedControl<Control: View>: View {
    let isChanging: Bool
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 12) {
            control.disabled(isChanging)
            if isChanging { ProgressView().accessibilityLabel("Saving…") }
        }
    }
}
