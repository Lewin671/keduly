import SwiftUI

/// A month that fills the window: a cell per day with that day's entries.
struct MonthGrid: View {
    @Environment(AppModel.self) private var model
    let day: Day
    let events: [Event]
    @State private var open: String?

    var body: some View {
        let first = day.startOfMonth.startOfWeek
        let weeks = first.days(until: day.endOfMonth) / 7 + 1
        let index = CalendarIndex(events: events, zone: model.zone)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(Format.weekdayLetters.enumerated()), id: \.offset) { at, letter in
                    Text(M("cal.weekday", letter)).font(.app(12)).foregroundStyle(at >= 5 ? Palette.label3 : Palette.label2).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 8)
                }
            }
            .padding(.bottom, 6)
            GeometryReader { geo in
                let height = geo.size.height / CGFloat(weeks)
                VStack(spacing: 0) {
                    ForEach(0..<weeks, id: \.self) { week in
                        let days = (0..<7).map { first.adding(days: week * 7 + $0) }
                        let bars = MonthBars(events: events, days: days)
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { column in
                                let cell = days[column]
                                MonthCell(day: cell, inMonth: cell.month == day.month, bars: bars.slots[column], entries: index.entries(on: cell).filter { !$0.allDay }, rows: max(1, Int((height - 30) / 19)), open: $open)
                                    .frame(width: geo.size.width / 7, height: height)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The all-day events of one week. A slot is a row of a day's cell, so that an event over several
/// days keeps one height and reads as one bar.
struct MonthBars {
    struct Slot {
        let event: Event
        /// Whether the bar goes on over the cell's left and right edges.
        let from: Bool
        let to: Bool
        /// The day of this week that carries the title.
        let titled: Bool
    }

    private(set) var slots: [[Slot?]] = Array(repeating: [], count: 7)

    init(events: [Event], days: [Day]) {
        let dated = events.filter { $0.allDay && $0.startDate != nil && $0.endDate != nil }
        for bar in AllDayLayout.rows(dated.map { ($0.startDate!, max($0.startDate!, $0.endDate!)) }, days: days) {
            let event = dated[bar.index]
            for column in bar.first...bar.last {
                while slots[column].count <= bar.row { slots[column].append(nil) }
                slots[column][bar.row] = Slot(event: event, from: days[column] > event.startDate!, to: days[column] < event.endDate!, titled: column == bar.first)
            }
        }
    }
}

private struct MonthCell: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let day: Day
    let inMonth: Bool
    let bars: [MonthBars.Slot?]
    let entries: [Event]
    let rows: Int
    @Binding var open: String?
    @State private var targeted = false
    @State private var creating = false

    var body: some View {
        let today = day == model.today
        // All-day events and what is waiting for an answer are kept first when not everything fits.
        let all = bars.compactMap { $0 }.count + entries.count, fits = bars.count + entries.count <= rows
        let shownBars = fits ? bars : Array(bars.prefix(max(0, rows - 1)))
        let left = max(0, rows - 1 - shownBars.count)
        let shown = fits ? entries : Array((entries.filter { $0.status == .tentative } + entries.filter { $0.status != .tentative }).prefix(left))
        let hidden = all - shownBars.compactMap { $0 }.count - shown.count
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                Spacer()
                Button { nav.show(day: day, .day) } label: {
                    Text(day.day == 1 ? L("date.md", day.month, 1) : String(day.day)).font(.app(12.5, today ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(today ? .white : !inMonth ? Palette.label3 : day.weekdayIndex >= 5 ? Palette.label2 : Palette.label)
                        .padding(.horizontal, day.day == 1 ? 6 : 0).frame(minWidth: 22, minHeight: 22).background(today ? Palette.red : .clear, in: Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel(L("date.md", day.month, day.day))
            }
            ForEach(shownBars.indices, id: \.self) { row in
                if let slot = shownBars[row] { bar(slot) } else { Color.clear.frame(height: 18) }
            }
            ForEach(shown, id: \.entryKey) { entry($0) }
            if hidden > 0 {
                Button(M("cal.more", hidden)) { nav.show(day: day, .day) }.buttonStyle(.plain).font(.app(11)).foregroundStyle(Palette.label2).padding(.leading, 5)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4).padding(.top, 4)
        .opacity(inMonth ? 1 : 0.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(targeted ? Palette.tint.opacity(0.16) : day.weekdayIndex >= 5 ? Palette.fill.opacity(0.5) : .clear)
        .overlay(alignment: .top) { Rectangle().fill(Palette.separator).frame(height: 0.5) }
        .overlay(alignment: .leading) { if day.weekdayIndex > 0 { Rectangle().fill(Palette.separator).frame(width: 0.5) } }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { creating = true }
        .contextMenu { Button(L("event.new")) { creating = true } }
        .popover(isPresented: $creating, arrowEdge: .bottom) { EventEditor(event: nil, day: day) { creating = false }.frame(width: 330).accountEnvironment(model) }
        .onDrop(of: [.kedulyItem], isTargeted: $targeted) { _ in dropped() }
    }

    private func bar(_ slot: MonthBars.Slot) -> some View {
        let event = slot.event, color = Palette.projectNS(model.project(event.projectId)?.color), key = "\(event.entryKey)|\(day)"
        let ends = RectangleCornerRadii(topLeading: slot.from ? 0 : 4, bottomLeading: slot.from ? 0 : 4, bottomTrailing: slot.to ? 0 : 4, topTrailing: slot.to ? 0 : 4)
        return Text(slot.titled ? event.title : " ").font(.app(11.5, .medium)).strikethrough(event.status == .leaving).lineLimit(1)
            .foregroundStyle(Palette.ink(color)).padding(.horizontal, 5)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: 18)
            .background(Palette.wash(color, event.status == .tentative ? 0.08 : 0.22), in: UnevenRoundedRectangle(cornerRadii: ends, style: .continuous))
            .padding(.leading, slot.from ? -4 : 0).padding(.trailing, slot.to ? -4 : 0)
            .contentShape(Rectangle())
            .onTapGesture { open = key }
            .contextMenu { EntryMenu(event: event, nav: nav) { open = key } }
            .popover(isPresented: Binding(get: { open == key }, set: { if !$0 && open == key { open = nil } }), arrowEdge: .bottom) { EntryPopover(event: event) { open = nil }.accountEnvironment(model) }
            .help(event.title)
            .accessibilityElement(children: .combine).accessibilityLabel(event.title).accessibilityAction { open = key }
    }

    private func entry(_ event: Event) -> some View {
        let color = event.habitId != nil && event.projectId == nil ? Palette.purpleNS : Palette.projectNS(model.project(event.projectId)?.color)
        let key = "\(event.entryKey)|\(day)", done = event.itemDone == true
        return HStack(spacing: 4) {
            if event.status == .tentative {
                Circle().strokeBorder(Color(nsColor: color), style: StrokeStyle(lineWidth: 1, dash: [2, 1.5])).frame(width: 7, height: 7)
            } else if event.isTask {
                Circle().strokeBorder(Color(nsColor: color), lineWidth: 1.5).frame(width: 7, height: 7)
            } else {
                Circle().fill(Color(nsColor: color)).frame(width: 7, height: 7)
            }
            Text(event.title).lineLimit(1).strikethrough(done || event.status == .leaving).foregroundStyle(done ? Palette.label2 : Palette.label)
            Spacer(minLength: 0)
            if let start = event.start, model.zone.day(of: start) == day { Text(model.zone.hhmm(start)).font(.app(10.5)).monospacedDigit().foregroundStyle(Palette.label2).fixedSize() }
        }
        .font(.app(11.5))
        .padding(.horizontal, 5).frame(height: 18)
        .background(open == key ? Palette.fill2 : .clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { open = key }
        .onDrag {
            // Only what can be moved carries itself; anything else drags as text.
            event.movable(model.zone) ? DragSession.start(.event(event), text: event.title) : NSItemProvider(object: event.title as NSString)
        }
        .contextMenu { EntryMenu(event: event, nav: nav) { open = key } }
        .popover(isPresented: Binding(get: { open == key }, set: { if !$0 && open == key { open = nil } }), arrowEdge: .trailing) { EntryPopover(event: event) { open = nil }.accountEnvironment(model) }
        .help(event.title)
        .accessibilityElement(children: .combine).accessibilityAction { open = key }
    }

    /// Items are planned for the day; an event moves to it and keeps its time.
    private func dropped() -> Bool {
        let model = model, day = day
        switch DragSession.payload {
        case .items(let items):
            Task { await model.plan(items, on: day) }
            return true
        case .event(let event):
            guard let start = event.start, let end = event.end, model.zone.day(of: start) != day else { return false }
            let from = model.zone.date(on: day, minutes: model.zone.minutes(of: start))
            let to = model.zone.calendar.date(byAdding: .minute, value: Int(end.timeIntervalSince(start) / 60), to: from) ?? from
            Task {
                _ = await model.write { api in
                    if let item = event.itemId { _ = try await api.scheduleItem(item, start: from, end: to) } else { _ = try await api.updateEvent(event.id, EventPatch(start: .set(from), end: .set(to))) }
                }
            }
            return true
        case nil: return false
        }
    }
}

/// Twelve small months; the depth of orange says how busy a day is.
struct YearGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let year: Int
    @State private var loader = Loader<[Day: Int]>()

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 300), spacing: 28)], alignment: .leading, spacing: 24) {
                ForEach(1...12, id: \.self) { month in
                    let first = Day(year: year, month: month, day: 1)
                    VStack(alignment: .leading, spacing: 6) {
                        Button(L("date.m", month)) { nav.show(day: first, .month) }
                            .buttonStyle(.plain).font(.app(15, .semibold)).foregroundStyle(first == model.today.startOfMonth ? Palette.red : Palette.label)
                        MonthDays(month: first, heat: loader.value ?? [:]) { nav.show(day: $0, .day) }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 10)
        }
        .task(id: "\(year) \(model.dataVersion)") { let year = year; await loader.load(model) { try await $0.heat(year: year) } }
    }
}
