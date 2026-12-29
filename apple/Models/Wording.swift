import Foundation

// How items, projects, suggestions and habits are worded, the same in every app.

enum ItemText {
    /// The deadline as a row words it. Red when overdue or due today.
    static func due(_ item: Item, today: Day) -> (text: String, hot: Bool)? {
        guard let due = item.dueDate else { return nil }
        let days = today.days(until: due)
        if days < 0 { return (L("item.overdue", -days), true) }
        return (L("due.label", Format.dueLabel(date: due, time: item.dueTime, today: today)), days == 0)
    }

    /// The planned day a row shows on its right, unless the deadline says it already. Today goes
    /// unsaid where the page is about a day, and is named in a project.
    static func planned(_ item: Item, today: Day, showToday: Bool) -> String? {
        // A day that has passed, of the plan or of a time block, counts as today: that is where the
        // item is listed. Rows only ask about an item with a block once that day is past.
        guard let day = item.block == nil ? item.plannedDate : today else { return nil }
        let planned = max(day, today)
        guard planned != item.dueDate, showToday || planned != today else { return nil }
        return Format.dayLabel(planned, today: today)
    }

    /// What the timer says of its item after the project: "1.5 小时 · 已得 2/4".
    static func focusFacts(_ item: Item, tomatoMinutes: Int) -> String? {
        var parts: [String] = []
        if let estimate = item.estimateMinutes { parts.append(Format.dur(estimate)) }
        if item.focus.tomatoes > 0 { parts.append(earned(item, tomatoMinutes: tomatoMinutes)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "已得 2/4", or just the count without an estimate.
    static func earned(_ item: Item, tomatoMinutes: Int) -> String {
        let need = FocusMath.tomatoesNeeded(estimateMinutes: item.estimateMinutes, tomatoMinutes: tomatoMinutes)
        return L("focus.earnedCount", need > 0 ? "\(item.focus.tomatoes)/\(need)" : String(item.focus.tomatoes))
    }
}

enum ProjectSummary {
    /// "7 件未完成 · 本周已专注 5 小时". Without open items only the focus time is left to say.
    static func text(open: Int, focusWeekMinutes: Int) -> String? {
        guard open > 0 else {
            return focusWeekMinutes > 0 ? L("project.focusWeekOnly", Format.span(focusWeekMinutes)) : nil
        }
        return L("project.open", open) + (focusWeekMinutes > 0 ? L("project.focusWeek", Format.span(focusWeekMinutes)) : "")
    }
}

enum EventText {
    /// When an event is on, as the list of `day` says it: one that began before shows when it ends.
    static func time(_ event: Event, on day: Day, zone: Zone) -> String {
        if event.allDay { return L("cal.allDay") }
        guard let start = event.start, let end = event.end else { return "" }
        if zone.day(of: start) >= day { return zone.hhmm(start) }
        return zone.day(of: end) > day ? L("cal.allDay") : L("cal.until", zone.hhmm(end))
    }
}

extension Focus {
    /// The line above the dial: only what the dial cannot say itself.
    var heading: String? {
        switch state {
        case .over: return L("focus.earned", tomatoesToday)
        case .rest: return roundDone >= roundSize ? L("focus.longRest") : L("focus.rest")
        case .idle, .work: return nil
        }
    }
}

enum SuggestionText {
    /// A plan as its row in the activity list says it: what happens, without repeating the title.
    static func plan(_ s: Suggestion, zone: Zone, today: Day) -> String {
        let slot = s.start.map { Format.slotLabel($0, zone: zone, today: today) } ?? ""
        switch s.kind {
        case .scheduleItem: return L("plan.schedule", slot)
        case .createItem: return s.start == nil ? L("plan.createItem") : L("plan.createItemAt", slot)
        case .createEvent:
            if let event = s.event, event.allDay == true, let day = event.startDate {
                return L("plan.createEvent", Format.dayLabel(day, today: today))
            }
            return L("plan.createEvent", (s.event?.start ?? s.start).map { Format.slotLabel($0, zone: zone, today: today) } ?? "")
        case .moveEvent:
            guard let from = s.event?.start else { return L("plan.move", slot) }
            return L("plan.moveFrom", Format.slotLabel(from, zone: zone, today: today), slot)
        case .deleteEvent, .deleteItem: return ""
        }
    }

    /// The second line of a row waiting for an answer.
    static func detail(_ s: Suggestion, zone: Zone, today: Day) -> String {
        [plan(s, zone: zone, today: today), s.isDeletion ? s.actor.name : "", s.reason].filter { !$0.isEmpty }.joined(separator: " · ")
    }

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
    /// The schedule: "每天 · 09:00 · 15 分钟".
    static func summary(_ habit: Habit) -> String {
        var parts = [weekdaysLabel(habit.weekdays)]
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

extension Item {
    /// The time it has or is proposed to have.
    var slot: (start: Date, end: Date)? {
        if let block { return (block.start, block.end) }
        return suggestion.map { ($0.start, $0.end) }
    }
}
