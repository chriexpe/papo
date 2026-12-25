//! The hosts whose links open without a question: adding one, and taking one off, which nobody has to
//! confirm because it only brings the question back.

import PapoModel
import SwiftUI

struct TrustedDomains: View {
    @Environment(AppModel.self) private var model
    @State private var isAdding = false

    var body: some View {
        SettingsPage(name: SettingsPlace.trustedDomains.name) {
            Section {
                if model.links.domains.isEmpty {
                    Text("No trusted domains.").foregroundStyle(Color.papoMuted).settingsRow()
                }
                ForEach(model.links.domains, id: \.self) { host in
                    HStack(spacing: 8) {
                        Text(verbatim: host).frame(maxWidth: .infinity, alignment: .leading)
                        IconButton("trash", "Remove \(host)") { model.links.distrust(host) }
                            .foregroundStyle(Color.papoMuted)
                            .accessibilityIdentifier("remove-domain")
                    }
                    .settingsRow()
                }
            }
            Section {
                Button {
                    isAdding = true
                } label: {
                    Text("Add a domain")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .settingsRow()
                .accessibilityIdentifier("add-domain")
            }
        }
        .animation(.smooth, value: model.links.domains)
        .sheet(isPresented: $isAdding) { DomainPanel(links: model.links) }
    }
}

/// What names no site stays in the field, with a line under it.
private struct DomainPanel: View {
    let links: LinkTrust

    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var isRefused = false
    @FocusState private var isTyping: Bool

    var body: some View {
        Panel(title: "Add a domain") {
            FormColumn {
                VStack(alignment: .leading, spacing: 8) {
                    FormField(name: "Domain") {
                        isTyping = true
                    } input: {
                        TextField("Domain", text: $typed, prompt: Text("example.org"))
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isTyping)
                            .submitLabel(.done)
                            .onSubmit(add)
                            .accessibilityIdentifier("domain")
                    }
                    if isRefused {
                        FeedbackLineView(
                            line: FeedbackLine(text: "Type a domain, like example.org.")
                        )
                        .padding(.horizontal, 16)
                    }
                }
                MainButton(name: "Add", isBusy: false, action: add)
                    .accessibilityIdentifier("save-domain")
            }
        }
        .onChange(of: typed) { isRefused = false }
        .onAppear { isTyping = true }
    }

    private func add() {
        guard let host = typedDomain(typed) else {
            isRefused = true
            isTyping = true
            return
        }
        links.trust(host)
        dismiss()
    }
}
