import Foundation

/// The loaded events, by the day they fall on in the account's zone.
struct CalendarIndex {
    let zone: Zone
    private let byDay: [Day: [Event]]

    init(events: [Event], zone: Zone) {
        self.zone = zone
        var byDay: [Day: [Event]] = [:]
        for event in events {
            let days: ClosedRange<Day>
            if event.allDay, let first = event.startDate, let last = event.endDate {
                // `end_date` is inclusive.
                days = first...max(first, last)
            } else if let start = event.start, let end = event.end {
                days = zone.days(from: start, to: end)
            } else {
                continue
            }
            var day = days.lowerBound
            while day <= days.upperBound {
                byDay[day, default: []].append(event)
                day = day.adding(days: 1)
            }
        }
        self.byDay = byDay
    }

    /// A day's entries: all-day ones first, then by start.
    func entries(on day: Day) -> [Event] {
        (byDay[day] ?? []).sorted { a, b in
            if a.allDay != b.allDay { return a.allDay }
            return (a.start ?? .distantPast, a.title) < (b.start ?? .distantPast, b.title)
        }
    }
}
