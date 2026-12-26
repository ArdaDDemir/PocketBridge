import SwiftUI

extension View {
    /// Names a control that shows only a symbol: in its tooltip and for VoiceOver. Without a name, VoiceOver reads out
    /// what the symbol looks like, "Arrow Up Circle" instead of "Send".
    func named(_ name: String) -> some View {
        help(name).accessibilityLabel(name)
    }
}
