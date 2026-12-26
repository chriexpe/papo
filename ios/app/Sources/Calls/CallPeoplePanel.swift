//! The panels about the people of a call: all of them in a list, and one of them. Whoever is chosen
//! from the list opens inside the same panel, so that there is never a panel over a panel.

import PapoFFI
import PapoModel
import SwiftUI

/// Everyone in a call: who talks comes first, the rest by name.
struct CallPeoplePanel: View {
    let account: OpenAccount
    let place: CallPlace
    /// Closes the panel. Inside of it `dismiss` leads only one page back.
    let close: () -> Void

    @Environment(AppModel.self) private var model

    private var people: [FfiCallPerson] {
        model.call.people(in: place, of: account.rooms)?.listed ?? []
    }

    var body: some View {
        Panel(title: "People in the call") {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if people.isEmpty {
                        Text("Nobody’s in the call")
                            .foregroundStyle(Color.papoMuted)
                            .padding(.vertical, 24)
                    }
                    ForEach(people, id: \.userId) { person in
                        NavigationLink(value: person) { row(person) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: person.spoken))
                            .accessibilityIdentifier("call-person-row")
                            .blockRow(
                                isFirst: person.userId == people.first?.userId,
                                isLast: person.userId == people.last?.userId)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .setsPanelHeight()
            .navigationDestination(for: FfiCallPerson.self) { person in
                CallPersonPage(account: account, person: person, close: close)
                    .navigationTitle(Text(verbatim: person.shownName))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { PanelCloseButton(close: close) }
                    }
            }
        }
        .closes(with: account, close)
    }

    private func row(_ person: FfiCallPerson) -> some View {
        HStack(spacing: 14) {
            CallFace(person: person, size: 28, account: account)
            Text(verbatim: person.shownName).fontWeight(.medium).lineLimit(1)
            Spacer(minLength: 0)
            CallMarks(person: person)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 50)
        .contentShape(.rect)
    }
}

/// Whom the panel is about.
struct CallPersonShown: Identifiable {
    let person: FfiCallPerson

    var id: String { person.userId }
}

extension View {
    /// Opens as soon as there is somebody in `shown`.
    func callPersonPanel(
        _ shown: Binding<CallPersonShown?>, of account: OpenAccount
    ) -> some View {
        let close = { shown.wrappedValue = nil }
        return sheet(item: shown) { shown in
            Panel(title: Text(verbatim: shown.person.shownName)) {
                CallPersonPage(account: account, person: shown.person, close: close)
            }
            .closes(with: account, close)
        }
    }

    /// The account can be signed out under the panel, and comes back as another one.
    fileprivate func closes(with account: OpenAccount, _ close: @escaping () -> Void) -> some View {
        modifier(ClosesWithAccount(account: account, close: close))
    }
}

private struct ClosesWithAccount: ViewModifier {
    let account: OpenAccount
    let close: () -> Void

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.onChange(of: model.open[account.id] === account) { _, isOpen in
            if !isOpen { close() }
        }
    }
}
