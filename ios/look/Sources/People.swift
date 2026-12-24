//! The people of a server and one person's profile, in the half-height panel.

import SwiftUI

/// What the sheet opens with.
enum PeoplePanel: Identifiable {
    case everyone
    case person(Person)

    var id: String {
        switch self {
        case .everyone: "everyone"
        case .person(let person): person.id
        }
    }
}

struct PeopleSheet: View {
    let panel: PeoplePanel
    /// Asked for from your own profile, which closes the panel.
    let openYou: () -> Void

    @Environment(LookModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Panel { background in
            first(background)
                .navigationDestination(for: Person.self) { person in
                    profile(person, background)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(role: .close) { dismiss() }.tint(.primary)
                            }
                        }
                }
        }
    }

    @ViewBuilder private func first(_ background: Visibility) -> some View {
        switch panel {
        case .everyone: everyone.scrollContentBackground(background)
        case .person(let person): profile(person, background)
        }
    }

    private func profile(_ person: Person, _ background: Visibility) -> some View {
        Profile(person: person) {
            openYou()
            dismiss()
        }
        .scrollContentBackground(background)
    }

    private var everyone: some View {
        List {
            Section("Online · \(Person.online.count)") { rows(Person.online) }
            Section("Offline · \(Person.offline.count)") { rows(Person.offline) }
        }
        .navigationTitle("People in \(Server.all[0].name)")
    }

    private func rows(_ people: [Person]) -> some View {
        ForEach(people) { person in
            NavigationLink(value: person) {
                HStack(spacing: 12) {
                    Picture(person, size: 36, presence: model.presence(of: person))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(person.name)
                        Text(model.presence(of: person).rawValue)
                            .font(.subheadline)
                            .foregroundStyle(Color.papoMuted)
                    }
                }
            }
            // A name alone also finds the author's button in the conversation behind.
            .accessibilityIdentifier("person-\(person.name)")
        }
    }
}

private struct Profile: View {
    let person: Person
    let openYou: () -> Void

    @Environment(LookModel.self) private var model

    var body: some View {
        List {
            Section {
                PersonCard(
                    person: person,
                    line: "\(person.handle) · \(model.presence(of: person).rawValue)")
            }
            Section {
                if person == .rowan {
                    Button(action: openYou) {
                        HStack {
                            label("You and settings", "user")
                            Spacer()
                            UnreadMark()
                        }
                    }
                } else {
                    Button {
                    } label: {
                        label("Message \(person.handle)", "chat")
                    }
                }
                Button {
                } label: {
                    label("Copy username", "copy")
                }
            }
        }
        .containerBackground(.clear, for: .navigation)
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// In a list, a button's label takes the tint unless it says otherwise.
    private func label(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(decorative: icon).foregroundStyle(Color.papoMuted)
            Text(title).foregroundStyle(Color.primary)
        }
    }
}

struct PersonCard: View {
    let person: Person
    let line: String

    @Environment(LookModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            Picture(person, size: 64, presence: model.presence(of: person))
            VStack(alignment: .leading, spacing: 0) {
                Text(person.name).font(.title3.weight(.semibold))
                Text(line).font(.subheadline).foregroundStyle(Color.papoMuted)
            }
        }
    }
}
