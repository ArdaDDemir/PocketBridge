import SwiftUI

/// Text field for a link that opens on the phone when the user presses Return or the button.
struct OpenLinkField: View {
    @ObservedObject var state: AppState
    let buttonTitle: String
    @State private var link = ""

    var body: some View {
        HStack {
            TextField("Link to open on phone (https://…)", text: $link)
                .textFieldStyle(.roundedBorder)
                .onSubmit(openLink)
            Button(buttonTitle, action: openLink)
                .fixedSize() // the long placeholder must not push the button out of a narrow card
                .disabled(!canOpenLink)
        }
    }

    private var canOpenLink: Bool {
        state.connectionState.isConnected && !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Return in the text field ends up here as well, even while the button is disabled.
    private func openLink() {
        guard canOpenLink else { return }
        state.sendHandoffURL(link)
        link = ""
    }
}
