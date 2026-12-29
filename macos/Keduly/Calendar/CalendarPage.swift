import SwiftUI

/// The calendar: day and week on a time axis, month and year as grids.
struct CalendarPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @AppStorage(Prefs.hiddenProjects) private var hidden = ""
    @State private var store = CalendarStore()
    @FocusState private var focused: Bool

    private var day: Day { nav.day ?? model.today }

    var body: some View {
        let range = CalendarStore.range(nav.span, day)
        VStack(alignment: .leading, spacing: 0) {
            if store.failed || model.unreachable { ErrorLine { await store.load(range, model); await model.poll() }.padding(.horizontal, 24) }
            title.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 10)
            switch nav.span {
            case .day: TimeGrid(days: [day], store: store, hidden: HiddenProjects.ids(hidden)).id("day")
            case .week: TimeGrid(days: (0..<7).map { day.startOfWeek.adding(days: $0) }, store: store, hidden: HiddenProjects.ids(hidden)).id("week")
            // Habits come round nearly every day: a month of them would hide everything else.
            case .month: MonthGrid(day: day, events: visible(range).filter { $0.habitId == nil })
            case .year: YearGrid(year: day.year)
            }
        }
        .background(SwipePager { by in nav.day = nav.span.step(day, by) })
        // The keyboard belongs to the calendar, not to the search field, which would take it otherwise.
        .focusable().focusEffectDisabled().focused($focused)
        .task {
            // The window gives the keyboard to its first field once the page is in, so ask after that.
            // A search being typed keeps it: emptying the field brings this page back too.
            if !nav.searching { focused = true }
            try? await Task.sleep(for: .milliseconds(120))
            if !nav.searching { focused = true }
        }
        .onChange(of: nav.searching) { _, searching in if !searching { focused = true } }
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            nav.day = nav.span.step(day, press.key == .leftArrow ? -1 : 1)
            return .handled
        }
        .task(id: LoadKey(range: range, version: model.dataVersion, year: nav.span == .year)) {
            guard nav.span != .year else { return }
            await store.load(range, model)
            // The neighbours, so that paging shows them at once.
            for by in [1, -1] where !Task.isCancelled { await store.load(CalendarStore.range(nav.span, nav.span.step(day, by)), model, ahead: true) }
        }
    }

    private struct LoadKey: Equatable {
        let range: ClosedRange<Day>
        let version: Int
        let year: Bool
    }

    private func visible(_ range: ClosedRange<Day>) -> [Event] {
        let hidden = HiddenProjects.ids(hidden)
        return store.events(range).filter { !($0.projectId.map(hidden.contains) ?? false) }
    }

    /// The bold part names the period, the light part adds to it.
    private var title: some View {
        let parts: (String, String)
        switch nav.span {
        case .day: parts = (Format.monthDay(day, today: model.today), Format.weekdayLong(day))
        case .week:
            // The Thursday decides which month and year a week belongs to.
            let thursday = day.startOfWeek.adding(days: 3)
            parts = (L("date.ym", thursday.year, thursday.month), M("cal.week", thursday.isoWeek))
        case .month: parts = (L("date.ym", day.year, day.month), "")
        case .year: parts = (L("date.y", day.year), "")
        }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(parts.0).font(.app(26, .bold)).tracking(-0.4)
            Text(parts.1).font(.app(26, .light)).foregroundStyle(Palette.label2)
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

extension Day {
    /// The ISO week number, of a day that is a Thursday.
    var isoWeek: Int { Day(year: year, month: 1, day: 1).days(until: self) / 7 + 1 }
}

/// The events and focus sessions of the ranges looked at. A range keeps what it last had until its
/// next answer, so paging and reloading never blank the grid.
@MainActor
@Observable
final class CalendarStore {
    private struct Loaded {
        var version: Int
        var events: [Event]
        var sessions: [FocusSession]
    }

    private var ranges: [ClosedRange<Day>: Loaded] = [:]
    private(set) var failed = false
    /// Blocks shown where they were just dropped, until the server's answer is loaded.
    var moved: [String: (start: Date, end: Date)] = [:]

    static func range(_ span: CalendarSpan, _ day: Day) -> ClosedRange<Day> {
        switch span {
        case .day: return day...day
        case .week: return day.startOfWeek...day.startOfWeek.adding(days: 6)
        case .month, .year: return day.startOfMonth.startOfWeek...day.endOfMonth.startOfWeek.adding(days: 6)
        }
    }

    func events(_ range: ClosedRange<Day>) -> [Event] {
        (ranges[range]?.events ?? []).map { event in
            guard event.status == .confirmed, let at = moved[event.entryKey] else { return event }
            var event = event
            event.start = at.start
            event.end = at.end
            return event
        }
    }

    func sessions(_ range: ClosedRange<Day>) -> [FocusSession] { ranges[range]?.sessions ?? [] }

    func load(_ range: ClosedRange<Day>, _ model: AppModel, ahead: Bool = false) async {
        let version = model.dataVersion
        if ahead, ranges[range]?.version == version { return }
        let from = model.zone.start(of: range.lowerBound), to = model.zone.start(of: range.upperBound.adding(days: 1))
        do {
            async let events = model.api.events(from: from, to: to)
            async let sessions = model.api.focusSessions(from: range.lowerBound, to: range.upperBound)
            let loaded = Loaded(version: version, events: try await events, sessions: try await sessions)
            // An older answer must not replace a newer one.
            guard version >= ranges[range]?.version ?? 0 else { return }
            ranges[range] = loaded
            if ranges.count > 12 { ranges = ranges.filter { $0.key == range || $0.value.version == version } }
            if !ahead { failed = false; model.noteReach(true) }
        } catch is CancellationError {
        } catch APIError.unauthenticated {
        } catch {
            guard !ahead, !Task.isCancelled else { return }
            failed = true
        }
    }
}

/// Two fingers sideways turn the page, once per swipe.
private struct SwipePager: NSViewRepresentable {
    let turn: (Int) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.turn = turn }
    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var turn: (Int) -> Void = { _ in }
        private var monitor: Any?
        private var x: CGFloat = 0
        private var y: CGFloat = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.scrolled(event)
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func scrolled(_ event: NSEvent) {
            guard event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            if event.phase == .began { x = 0; y = 0 }
            if event.phase == .changed { x += event.scrollingDeltaX; y += event.scrollingDeltaY }
            if event.phase == .ended {
                if abs(x) > 60, abs(x) > abs(y) * 2 { turn(x < 0 ? 1 : -1) }
                x = 0
                y = 0
            }
        }
    }
}

/// What a click on an entry shows: the suggestion behind it, the item, the habit, or the event.
struct EntryPopover: View {
    @Environment(AppModel.self) private var model
    let event: Event
    let close: () -> Void

    var body: some View {
        if let habit = event.habitId, let date = event.habitDate {
            OccurrenceLookup(habit: habit, date: date, close: close)
        } else if event.status != .confirmed, let id = event.suggestionId {
            SuggestionLookup(id: id, close: close)
        } else if let id = event.itemId {
            ItemLookup(id: id, close: close)
        } else {
            EventEditor(event: event, day: event.startDate ?? event.start.map(model.zone.day) ?? model.today, done: close).frame(width: 330)
        }
    }
}

private struct ItemLookup: View {
    @Environment(AppModel.self) private var model
    let id: String
    let close: () -> Void
    @State private var loader = Loader<Item>()

    var body: some View {
        Group {
            if let item = loader.value {
                ItemCard(source: item, framed: false, close: close)
            } else if loader.failed {
                Text(L("error.not_found")).padding(20)
            } else {
                ProgressView().controlSize(.small).padding(30)
            }
        }
        .frame(width: 400)
        .task { let id = id; await loader.load(model) { try await $0.item(id) } }
    }
}

private struct SuggestionLookup: View {
    @Environment(AppModel.self) private var model
    let id: String
    let close: () -> Void
    @State private var loader = Loader<[Suggestion]>()

    var body: some View {
        Group {
            if let suggestion = loader.value?.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(suggestion.title).font(.app(15, .semibold))
                    SuggestionCard(title: SuggestionText.what(suggestion, zone: model.zone, today: model.today), reason: suggestion.reason, actor: suggestion.actor.name, id: id, onDecided: close)
                }
                .padding(16)
            } else if loader.failed || loader.value != nil {
                Text(L("error.not_found")).padding(20)
            } else {
                ProgressView().controlSize(.small).padding(30)
            }
        }
        .frame(width: 320)
        .task { await loader.load(model) { try await $0.pendingSuggestions() } }
    }
}
