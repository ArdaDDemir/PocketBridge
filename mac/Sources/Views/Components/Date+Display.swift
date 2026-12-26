import Foundation

// How all pages write dates and times.

extension Date {

    /// "Today" or "Yesterday"; nil for any other day.
    var relativeDayName: String? {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return L("Today") }
        if calendar.isDateInYesterday(self) { return L("Yesterday") }
        return nil
    }

    /// The time as macOS itself writes it in the user's region: 08:45 or 8:45 AM. The newer
    /// `formatted(date:time:)` leaves out the zero where it belongs, for example in Germany.
    var timeLabel: String {
        DateFormatter.localizedString(from: self, dateStyle: .none, timeStyle: .short)
    }

    /// For the end of a list row, where there is little room: the time for today, "Yesterday", "Dec 3", or
    /// "12/28/25" for a day in another year.
    var listLabel: String {
        if Calendar.current.isDateInToday(self) { return timeLabel }
        if let name = relativeDayName { return name }
        if isInCurrentYear { return formatted(.dateTime.day().month()) }
        return DateFormatter.localizedString(from: self, dateStyle: .short, timeStyle: .none)
    }

    /// Heading above everything from one day: "Today", "Yesterday", "Thursday, December 3", or
    /// "Sunday, December 28, 2025" for a day in another year.
    var dayHeading: String {
        let format = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        return relativeDayName ?? formatted(isInCurrentYear ? format : format.year())
    }

    private var isInCurrentYear: Bool {
        Calendar.current.isDate(self, equalTo: Date(), toGranularity: .year)
    }
}
