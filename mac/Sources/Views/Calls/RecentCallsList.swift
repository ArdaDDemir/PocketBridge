import SwiftUI

/// The phone's call log, newest call first: the left column of the Calls tab in its "Recent Calls" mode.
/// A click on a call selects its number, the green button calls back at once.
struct RecentCallsList: View {
    @ObservedObject var state: AppState
    let onSelectNumber: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if state.callLogPermissionMissing && state.callLog.isEmpty {
                Placeholder(icon: "lock.fill", text: permissionHint)
            } else if state.callLog.isEmpty {
                Placeholder(icon: "phone.badge.clock",
                            text: state.connectionState.isConnected
                                ? L("No calls yet.")
                                : L("Once connected, your recent calls appear here."))
            } else {
                if state.callLogPermissionMissing { PermissionNote(text: permissionHint) }
                callList
            }
        }
    }

    private var permissionHint: String {
        L("On the phone, open PocketBridge → Permissions → App permissions and allow the call log.")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Recent Calls").font(.title2.weight(.bold))
            Spacer()
            Button {
                state.requestCallLogRefresh()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .named(L("Refresh call log from phone"))
            .disabled(!state.connectionState.isConnected)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private var callList: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(state.callLog) { call in
                    CallLogRow(state: state, call: call) {
                        onSelectNumber(call.number)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
    }
}

/// Why there are no calls to show, centered in the column.
private struct Placeholder: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: icon).font(.system(size: 30)).foregroundColor(.secondary)
            Text(text).font(.callout).foregroundColor(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }
}

/// One call: who it was, what kind of call, how long and when.
private struct CallLogRow: View {
    @ObservedObject var state: AppState
    let call: CallLogItem
    let onSelect: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) { details }
            .buttonStyle(.plain)
            // On top of it, because a button cannot contain another one.
            .overlay(alignment: .trailing) { callBackButton.padding(.trailing, 10) }
            .onHover { isHovering = $0 }
    }

    private var details: some View {
        HStack(spacing: 10) {
            ContactAvatar(name: displayName, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(displayName)
                    .font(.body.weight(.medium))
                    .foregroundColor(call.isMissed ? .red : .primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: kind.icon).font(.caption2).foregroundColor(kind.color)
                    Text([kind.label, durationText].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundColor(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.9) // for a long call next to a long date
                }
            }
            Spacer(minLength: 6)
            Text(call.date.listLabel).font(.caption).foregroundColor(.secondary).fixedSize()
        }
        .padding(.leading, 10)
        .padding(.trailing, 46) // leaves room for the call-back button
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(isHovering ? Color.secondary.opacity(0.1) : Color.clear))
        .contentShape(Rectangle())
    }

    private var callBackButton: some View {
        Button {
            state.sendCallAction("dial", number: call.number)
        } label: {
            Image(systemName: "phone.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.green))
        }
        .buttonStyle(.plain)
        .named(L("Call back on phone"))
        .disabled(call.number.isEmpty || !state.connectionState.isConnected)
        .opacity(isHovering ? 1 : 0.75)
    }

    // MARK: Texts

    /// The name from the phone's call log, else the one from the synced contacts, else the number.
    private var displayName: String {
        if let name = call.name, !name.isEmpty { return name }
        if let name = state.contactName(for: call.number), !name.isEmpty { return name }
        return call.number.isEmpty ? L("Hidden number") : call.number
    }

    private var kind: (icon: String, color: Color, label: String) {
        switch call.type {
        case "outgoing": return ("phone.arrow.up.right.fill", .secondary, L("Outgoing"))
        case "missed": return ("phone.arrow.down.left.fill", .red, L("Missed"))
        case "rejected": return ("phone.down.fill", .red, L("Rejected"))
        case "blocked": return ("hand.raised.fill", .red, L("Blocked"))
        case "voicemail": return ("recordingtape", .secondary, L("Voicemail"))
        default: return ("phone.arrow.down.left.fill", .secondary, L("Incoming"))
        }
    }

    /// nil for a call that nobody answered.
    private var durationText: String? {
        guard call.duration > 0 else { return nil }
        let minutes = call.duration / 60
        let seconds = call.duration % 60
        return minutes > 0 ? L("%ld min %ld sec", minutes, seconds) : L("%ld sec", seconds)
    }
}
