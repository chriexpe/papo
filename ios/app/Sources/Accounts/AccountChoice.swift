//! The link between signing in and creating an account. What was typed stays.

import SwiftUI

struct AccountChoice: View {
    @Binding var isNew: Bool
    let changed: () -> Void

    var body: some View {
        LinkButton(
            name: isNew ? "Already have an account? Sign in" : "New here? Create an account"
        ) {
            isNew.toggle()
            changed()
        }
        .accessibilityIdentifier(isNew ? "to-sign-in" : "to-create-account")
    }
}
