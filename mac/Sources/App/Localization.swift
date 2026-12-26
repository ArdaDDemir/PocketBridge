import Foundation

// Texts the user sees. The key of a text is its English version. The translations are in
// mac/Strings/parts/*.json; tools/l10n.py turns them into Resources/<language>.lproj/Localizable.strings.
// A text without a translation stays English. The event log (appendLog) is written in English.
//
// SwiftUI looks up a fixed text by itself, but only where it is written directly into one of its own views:
// Text("English"), Button("English"). These need the functions below:
// - a text with a value in it: Text(L("%@ connected", name))
// - a text that is passed on as a String: OverviewCard(title: L("Battery")). tools/l10n.py finds an L("…") without
//   a translation, but not a missing L().

/// Translates a fixed text.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Translates a text with values in it: `L("%d files", count)`. Placeholders are `%@`, `%d`, `%ld`, and
/// `%1$@` when a language needs another order.
func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), locale: Locale.current, arguments: args)
}
