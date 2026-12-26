import SwiftUI

/// The Log tab: the lines that `AppState.appendLog` collected, oldest first.
struct LogsTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Connection & Event Log")
                    .font(.title2.weight(.bold))
                Spacer()
                Button("Copy All") {
                    state.putOnClipboard([state.logs.joined(separator: "\n") as NSString])
                }
                .disabled(state.logs.isEmpty)
                Button("Clear") {
                    state.logs.removeAll()
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(state.logs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
            }
        }
    }
}
