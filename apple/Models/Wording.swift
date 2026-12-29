import Foundation

// How items, projects, suggestions and habits are worded, the same in every app.

enum ItemText {
    /// The deadline as a row words it. Red when overdue or due today or tomorrow.
    static func due(_ item: Item, today: Day) -> (text: String, hot: Bool)? {
        guard let due = item.dueDate else { return nil }
        let days = today.days(until: due)
        if days < 0 { return (L("item.overdue", -days), true) }
        return (L("due.label", Format.dueLabel(date: due, time: item.dueTime, today: today)), days <= 1)
    }

    /// "已得 2/4", or just the count without an estimate.
    static func earned(_ item: Item, tomatoMinutes: Int) -> String {
        let need = FocusMath.tomatoesNeeded(estimateMinutes: item.estimateMinutes, tomatoMinutes: tomatoMinutes)
        return L("focus.earnedCount", need > 0 ? "\(item.focus.tomatoes)/\(need)" : String(item.focus.tomatoes))
    }
}

enum ProjectSummary {
    /// "7 件未完成，4 件没排进日历 · 本周已专注 5 小时". Without open items only the focus time is left to say.
    static func text(open: Int, unplanned: Int, focusWeekMinutes: Int) -> String? {
        guard open > 0 else {
            return focusWeekMinutes > 0 ? L("project.focusWeekOnly", Format.span(focusWeekMinutes)) : nil
        }
        var text = L("project.open", open)
        text += unplanned > 0 ? L("project.unplanned", unplanned) : L("project.allPlanned")
        if focusWeekMinutes > 0 { text += L("project.focusWeek", Format.span(focusWeekMinutes)) }
        return text
    }
}

enum SuggestionText {
    /// What a suggestion would do, in a few words.
    static func what(_ s: Suggestion, zone: Zone, today: Day) -> String {
        func slot(_ start: Date?, _ end: Date?) -> String {
            guard let start, let end else { return "" }
            return Format.rangeLabel(start: start, end: end, zone: zone, today: today)
        }
        switch s.kind {
        case .scheduleItem: return L("suggest.scheduleTitle", slot(s.start, s.end))
        case .createItem: return s.start == nil ? L("suggest.createItem") : L("suggest.createItemAt", slot(s.start, s.end))
        case .createEvent:
            if let event = s.event, event.allDay == true, let day = event.startDate {
                return L("suggest.createEvent", Format.dayLabel(day, today: today))
            }
            return L("suggest.createEvent", slot(s.event?.start ?? s.start, s.event?.end ?? s.end))
        case .moveEvent: return L("suggest.move", slot(s.start, s.end))
        case .deleteEvent: return L("suggest.deleteEvent")
        case .deleteItem: return L("suggest.deleteItem")
        }
    }
}

enum HabitFormat {
    static func summary(_ habit: Habit, project: Project?) -> String {
        var parts: [String] = []
        if let project { parts.append(project.name) }
        parts.append(weekdaysLabel(habit.weekdays))
        if !habit.time.isEmpty {
            parts.append(habit.dayOffset == 1 ? "次日 \(habit.time)" : habit.time)
        } else {
            parts.append(L("habit.untimedShort"))
        }
        if habit.durationMinutes > 0 { parts.append(Format.dur(habit.durationMinutes)) }
        return parts.joined(separator: " · ")
    }

    static func weekdaysLabel(_ days: [Int]) -> String {
        let sorted = Array(Set(days)).sorted()
        if sorted == [1, 2, 3, 4, 5, 6, 7] { return L("habit.everyDay") }
        if sorted == [1, 2, 3, 4, 5] { return L("habit.weekdaysShort") }
        if sorted == [6, 7] { return L("habit.weekendsShort") }
        let letters = Format.weekdayLetters
        return "周" + sorted.compactMap { (1...7).contains($0) ? letters[$0 - 1] : nil }.joined(separator: "·")
    }
}
