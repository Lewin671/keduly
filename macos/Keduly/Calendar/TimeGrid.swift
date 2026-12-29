import SwiftUI

/// Day and week: a column per day over 24 hours. Rows are wall-clock hours of the account's zone.
struct TimeGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let days: [Day]
    let store: CalendarStore
    let hidden: Set<String>

    static let gutter: CGFloat = 54
    /// The height a short event keeps so that its title stays readable.
    static let minHeight: CGFloat = 18
    /// A fresh view opens a little before the working day.
    private static let opensAt = 7.4

    @State private var scroll: ScrollPosition
    @State private var offset: CGFloat = 0
    @State private var viewport: CGSize = .zero
    @State private var drag: Drag?
    /// The pointer inside the visible part, which scrolls when it nears an edge.
    @State private var pointer: CGPoint?
    /// The stretch a new event is being made for, while its popover is open.
    @State private var creating: Slot?
    @State private var open: String?

    init(days: [Day], store: CalendarStore, hidden: Set<String>) {
        self.days = days
        self.store = store
        self.hidden = hidden
        _scroll = State(initialValue: ScrollPosition(y: Self.opensAt * (days.count > 1 ? 48 : 56)))
    }

    /// A stretch on one of the days, in minutes from its midnight.
    struct Slot: Equatable {
        var day: Day
        var start: Int
        var end: Int
    }

    private struct Drag {
        enum Kind { case create, move, resize }
        let kind: Kind
        /// What is moved: an event of the grid, or items from a list.
        var event: Event?
        var title: String
        var color: NSColor
        /// Minutes between the block's start and where it was grabbed.
        var grab: Int
        var length: Int
        /// The slot it started from.
        var origin: Slot
        var slot: Slot
    }

    private var hour: CGFloat { days.count > 1 ? 48 : 56 }
    private var column: CGFloat { max(1, (viewport.width - Self.gutter - 10) / CGFloat(days.count)) }

    var body: some View {
        let range = days.first!...days.last!
        let events = store.events(range).filter { !($0.projectId.map(hidden.contains) ?? false) }
        let index = CalendarIndex(events: events, zone: model.zone)
        VStack(spacing: 0) {
            if days.count > 1 { header }
            AllDayStrip(days: days, events: events.filter(\.allDay))
            Divider()
            ScrollView {
                ZStack(alignment: .topLeading) {
                    TimelineView(.everyMinute) { _ in
                        HourLines(hour: hour, days: days, now: days.contains(model.today) ? model.zone.minutes(of: model.serverNow) : nil)
                    }
                    background
                    ForEach(Array(days.enumerated()), id: \.element) { column, day in
                        DayColumn(day: day, events: index.entries(on: day).filter { !$0.allDay }, sessions: store.sessions(range).filter { !($0.projectId.map(hidden.contains) ?? false) },
                                  hour: hour, week: days.count > 1, dragged: drag?.kind == .create ? nil : drag?.event?.entryKey, open: $open, grab: grab)
                            .frame(width: self.column - 1, height: 24 * hour)
                            .offset(x: Self.gutter + CGFloat(column) * self.column)
                    }
                    ghost
                    if days.contains(model.today) { NowLine(days: days, hour: hour, column: column) }
                }
                .frame(height: 24 * hour, alignment: .topLeading)
                .padding(.top, 8).padding(.bottom, 20)
            }
            .scrollPosition($scroll)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in offset = new }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
            .coordinateSpace(.named("viewport"))
            .onDrop(of: [.kedulyItem], delegate: ItemDrop(grid: self))
        }
        .task(id: pointer != nil) { await scrollAtEdges() }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.gutter)
            ForEach(days, id: \.self) { day in
                let today = day == model.today
                Button { nav.show(day: day, .day) } label: {
                    HStack(spacing: 4) {
                        Text(Format.weekdayShort(day)).foregroundStyle(today ? Palette.red : Palette.label2)
                        Text(String(day.day)).fontWeight(today ? .semibold : .regular).foregroundStyle(today ? .white : day.weekdayIndex >= 5 ? Palette.label2 : Palette.label)
                            .frame(minWidth: 24, minHeight: 24).background(today ? Palette.red : .clear, in: Circle())
                    }
                    .font(.app(14)).frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Color.clear.frame(width: 10)
        }
        .frame(height: 32)
    }

    // MARK: Empty space

    private var background: some View {
        Color.clear.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("viewport"))
                .onChanged { value in
                    if drag == nil {
                        guard value.startLocation.x > Self.gutter, let at = place(value.startLocation) else { return }
                        creating = nil
                        let from = Slot(day: at.day, start: snapDown(at.minutes), end: snapDown(at.minutes) + 15)
                        drag = Drag(kind: .create, title: L("event.new"), color: Palette.projectNS(nil), grab: 0, length: 0, origin: from, slot: from)
                    }
                    follow(value.location)
                }
                .onEnded { _ in drop() })
            .gesture(SpatialTapGesture(count: 2, coordinateSpace: .named("viewport")).onEnded { value in
                guard value.location.x > Self.gutter, let at = place(value.location) else { return }
                let start = min(snapDown(at.minutes), 23 * 60)
                creating = Slot(day: at.day, start: start, end: start + 60)
            })
            .contextMenu {
                Button(L("event.new")) { nav.sheet = .newEvent(days.count == 1 ? days[0] : model.today) }
                Button(M("cal.today")) { nav.day = nil }
            }
    }

    // MARK: Dragging

    /// The day and minute under a point of the visible part.
    private func place(_ point: CGPoint) -> (day: Day, minutes: Int)? {
        let index = Int(((point.x - Self.gutter) / column).rounded(.down))
        let minutes = Int((point.y + offset - 8) / hour * 60)
        return (days[min(max(index, 0), days.count - 1)], min(max(minutes, 0), 1440))
    }

    private func snapDown(_ minutes: Int) -> Int { min(minutes / 15 * 15, 1425) }
    private func snap(_ minutes: Int) -> Int { Int((Double(minutes) / 15).rounded()) * 15 }

    /// A drag that began on a block: its body moves it, its lower edge resizes it.
    private func grab(_ event: Event, _ day: Day, _ resizing: Bool, _ value: DragGesture.Value, _ ended: Bool) {
        if ended { return drop() }
        if drag == nil {
            guard event.movable(model.zone), let start = event.start, let end = event.end, let at = place(value.startLocation) else { return }
            open = nil
            creating = nil
            let from = model.zone.minutes(of: start), length = Int(end.timeIntervalSince(start) / 60)
            let slot = Slot(day: day, start: from, end: from + length)
            drag = Drag(kind: resizing ? .resize : .move, event: event, title: event.title, color: Palette.projectNS(model.project(event.projectId)?.color),
                        grab: at.minutes - from, length: length, origin: slot, slot: slot)
        }
        follow(value.location)
    }

    private func follow(_ point: CGPoint) {
        pointer = point
        guard var drag, let at = place(point) else { return }
        drag.slot = Self.landing(drag.kind == .create ? .create : drag.kind == .resize ? .resize : .move, origin: drag.origin, day: at.day, minutes: at.minutes, grab: drag.grab, length: drag.length)
        self.drag = drag
    }

    enum Motion { case create, move, resize }

    /// Where a drag would land with the pointer at `minutes` of `day`, in steps of 15 minutes and inside one day.
    nonisolated static func landing(_ motion: Motion, origin: Slot, day: Day, minutes: Int, grab: Int, length: Int) -> Slot {
        func snap(_ minutes: Int) -> Int { Int((Double(minutes) / 15).rounded()) * 15 }
        switch motion {
        case .create:
            let to = min(max(snap(minutes), 0), 1440)
            return to > origin.start ? Slot(day: origin.day, start: origin.start, end: to) : Slot(day: origin.day, start: min(to, origin.start), end: origin.end)
        case .move:
            // The minutes past the quarter an event starts at are kept only until it is moved.
            let start = min(max(snap(minutes - grab), 0), max(0, 1440 - length))
            return Slot(day: day, start: start, end: start + length)
        case .resize:
            let end = snap(origin.end + minutes - grab - origin.start)
            return Slot(day: origin.day, start: origin.start, end: min(max(end, origin.start + 15), 1440))
        }
    }

    /// While the pointer rests near the top or bottom edge the axis moves under it.
    private func scrollAtEdges() async {
        while !Task.isCancelled, let point = pointer {
            let edge: CGFloat = 36, limit = 24 * hour + 28 - viewport.height
            let pull = point.y < edge ? point.y - edge : point.y > viewport.height - edge ? point.y - (viewport.height - edge) : 0
            if pull != 0, limit > 0 {
                let next = min(max(offset + pull * 0.3, 0), limit)
                if next != offset {
                    scroll.scrollTo(y: next)
                    follow(point)
                }
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func dates(_ slot: Slot) -> (start: Date, end: Date) {
        let start = model.zone.date(on: slot.day, minutes: slot.start)
        // Wall-clock ends, and the next day's first moment for midnight.
        return (start, slot.end >= 1440 ? model.zone.start(of: slot.day.adding(days: 1)) : model.zone.date(on: slot.day, minutes: slot.end))
    }

    private func drop() {
        pointer = nil
        guard let done = drag else { return }
        drag = nil
        guard let event = done.event else {
            if done.kind == .create { creating = done.slot }
            return
        }
        guard done.slot != done.origin else { return }
        var to = dates(done.slot)
        // Moving keeps the length even across a clock change.
        if done.kind == .move { to.end = model.zone.calendar.date(byAdding: .minute, value: done.length, to: to.start) ?? to.end }
        let key = event.entryKey, start = to.start, end = to.end, range = days.first!...days.last!
        store.moved[key] = to
        Task {
            _ = await model.write { api in
                if let item = event.itemId { _ = try await api.scheduleItem(item, start: start, end: end) } else { _ = try await api.updateEvent(event.id, EventPatch(start: .set(start), end: .set(end))) }
            }
            await store.load(range, model)
            store.moved[key] = nil
        }
    }

    // MARK: What is being dragged or made

    @ViewBuilder private var ghost: some View {
        if let drag {
            box(drag.slot, title: drag.title, color: drag.color).offset(origin(drag.slot)).allowsHitTesting(false)
        } else if let creating {
            let late = days.count > 1 && (days.firstIndex(of: creating.day) ?? 0) > 3
            NewEventSlot(edge: late ? .leading : .trailing, close: { self.creating = nil }) {
                box(creating, title: L("event.new"), color: Palette.projectNS(nil))
            } editor: {
                EventEditor(event: nil, day: creating.day, slot: dates(creating)) { self.creating = nil }.frame(width: 330).accountEnvironment(model)
            }
            .id("\(creating.day) \(creating.start) \(creating.end)")
            .offset(origin(creating))
        }
    }

    private func origin(_ slot: Slot) -> CGSize {
        CGSize(width: Self.gutter + CGFloat(days.firstIndex(of: slot.day) ?? 0) * column + 2, height: CGFloat(slot.start) / 60 * hour + 1)
    }

    private func box(_ slot: Slot, title: String, color: NSColor) -> some View {
        let height = max(CGFloat(slot.end - slot.start) / 60 * hour - 2, Self.minHeight)
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.app(12, .semibold)).lineLimit(1)
            if height > 30 { Text("\(Zone.hhmm(slot.start))–\(Zone.hhmm(slot.end))").font(.app(11)).monospacedDigit() }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7).padding(.vertical, height > 30 ? 4 : 1)
        .frame(width: column - 5, height: height, alignment: .topLeading)
        .background(Color(nsColor: color).opacity(0.88), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
        .overlay(alignment: height > 30 ? .topTrailing : .trailing) {
            // The start alone where the block is too low for its range.
            if height <= 30 { Text(Zone.hhmm(slot.start)).font(.app(10)).foregroundStyle(.white.opacity(0.9)).padding(.trailing, 6) }
        }
    }

    /// Items from a list over the grid: a block of their length follows the pointer.
    struct ItemDrop: DropDelegate {
        let grid: TimeGrid

        func validateDrop(info: DropInfo) -> Bool { !DragSession.items.isEmpty }

        func dropEntered(info: DropInfo) { move(info) }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            move(info)
            return DropProposal(operation: .move)
        }

        func dropExited(info: DropInfo) {
            grid.drag = nil
            grid.pointer = nil
        }

        func performDrop(info: DropInfo) -> Bool {
            move(info)
            guard let slot = grid.drag?.slot else { return false }
            let items = DragSession.items, model = grid.model
            grid.drag = nil
            grid.pointer = nil
            Task { await model.schedule(items, at: model.zone.date(on: slot.day, minutes: slot.start)) }
            return true
        }

        private func move(_ info: DropInfo) {
            let items = DragSession.items
            guard let first = items.first else { return }
            if grid.drag == nil {
                let length = min(1440, items.reduce(0) { $0 + $1.blockMinutes }), slot = Slot(day: grid.days[0], start: 0, end: length)
                grid.drag = Drag(kind: .move, title: items.count == 1 ? first.title : M("drag.count", items.count), color: Palette.projectNS(grid.model.project(first.projectId)?.color),
                                 grab: 0, length: length, origin: slot, slot: slot)
            }
            grid.follow(info.location)
        }
    }
}

/// The block a new event will be, with its editor beside it.
private struct NewEventSlot<Block: View, Editor: View>: View {
    let edge: Edge
    let close: () -> Void
    @ViewBuilder let block: Block
    @ViewBuilder let editor: Editor
    /// Opened once the block is on screen: a popover has nothing to point at before.
    @State private var open = false

    var body: some View {
        block
            .popover(isPresented: $open, arrowEdge: edge) { editor }
            .onAppear { open = true }
            .onChange(of: open) { _, now in if !now { close() } }
    }
}

extension Event {
    /// Confirmed, editable and within one day: what can be dragged.
    func movable(_ zone: Zone) -> Bool {
        guard status == .confirmed, !readonly, !allDay, habitId == nil, let start, let end, end > start else { return false }
        return zone.day(of: start) == zone.day(of: end.addingTimeInterval(-1))
    }

    /// Whether it stands for something to tick rather than something to attend.
    var isTask: Bool { itemId != nil || habitId != nil }
}

private struct HourLines: View {
    let hour: CGFloat
    let days: [Day]
    /// The minute the red line is at, whose label takes the place of an hour's.
    let now: Int?

    var body: some View {
        Canvas { context, size in
            let gutter = TimeGrid.gutter, column = (size.width - gutter - 10) / CGFloat(days.count)
            for (index, day) in days.enumerated() {
                let x = gutter + CGFloat(index) * column
                if days.count > 1 && day.weekdayIndex >= 5 { context.fill(Path(CGRect(x: x, y: 0, width: column, height: size.height)), with: .color(Palette.fill.opacity(0.5))) }
                if days.count > 1 { context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 0.5, height: size.height)), with: .color(Palette.separator)) }
            }
            for h in 0...24 {
                context.fill(Path(CGRect(x: gutter, y: CGFloat(h) * hour, width: size.width - gutter, height: 0.5)), with: .color(Palette.separator))
                if h > 0 && h < 24 && now.map({ abs($0 - h * 60) >= 15 }) != false {
                    context.draw(Text(Zone.hhmm(h * 60)).font(.app(10.5)).foregroundStyle(Palette.label2), at: CGPoint(x: gutter - 8, y: CGFloat(h) * hour), anchor: .trailing)
                }
            }
        }
        .frame(height: 24 * hour + 1)
        .accessibilityHidden(true)
    }
}

/// The current time: a red line, stronger on today's column, with the time in the margin.
private struct NowLine: View {
    @Environment(AppModel.self) private var model
    let days: [Day]
    let hour: CGFloat
    let column: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = model.serverNow, y = CGFloat(model.zone.minutes(of: now)) / 60 * hour
            let x = TimeGrid.gutter + CGFloat(days.firstIndex(of: model.today) ?? 0) * column
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Palette.red.opacity(0.35)).frame(height: 1).padding(.leading, TimeGrid.gutter).offset(y: y)
                Rectangle().fill(Palette.red).frame(width: column, height: 2).offset(x: x, y: y - 0.5)
                Circle().fill(Palette.red).frame(width: 8, height: 8).offset(x: x - 4, y: y - 3.5)
                Text(model.zone.hhmm(now)).font(.app(10, .semibold)).monospacedDigit().foregroundStyle(.white)
                    .frame(width: 38, height: 16).background(Palette.red, in: Capsule()).offset(x: 10, y: y - 7.5)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// One day's blocks: events, time blocks, and the focus sessions nothing was planned for.
private struct DayColumn: View {
    @Environment(AppModel.self) private var model
    let day: Day
    let events: [Event]
    let sessions: [FocusSession]
    let hour: CGFloat
    let week: Bool
    let dragged: String?
    @Binding var open: String?
    let grab: (Event, Day, Bool, DragGesture.Value, Bool) -> Void

    private enum Entry {
        case event(Event)
        case session(FocusSession)

        var id: String {
            switch self {
            case .event(let event): return event.entryKey
            case .session(let session): return "session|" + session.id
            }
        }
    }

    /// A block of the layout with the entry it is for, which keeps its identity when lanes change.
    private struct Placed: Identifiable {
        let id: String
        let entry: Int
        let block: DayLayout.Block

        init?(_ block: DayLayout.Block, id: (Int) -> String) {
            guard case .entry(let entry) = block.content else { return nil }
            self.id = id(entry)
            self.entry = entry
            self.block = block
        }
    }

    var body: some View {
        let now = model.serverNow
        let done = sessions.compactMap { session in model.zone.span(start: session.start, end: min(session.end, max(now, session.start)), on: day).map { (session, $0) } }
        let alone = done.filter { SessionPlacing.standsAlone($0.0, until: now, among: events) }
        let planned = events.compactMap { event -> (Entry, (start: Int, end: Int))? in
            guard let start = event.start, let end = event.end, let span = model.zone.span(start: start, end: end, on: day) else { return nil }
            return (.event(event), span)
        }
        let entries = planned + alone.map { (.session($0.0), $0.1) }
        let blocks = DayLayout.layout(entries.map { .init(start: $0.1.start, end: $0.1.end) }, minMinutes: Int((TimeGrid.minHeight + 2) / hour * 60), maxLanes: nil)
        GeometryReader { geo in
            ForEach(done.filter { item in !alone.contains { $0.0.id == item.0.id } }, id: \.0.id) { session, span in
                RoundedRectangle(cornerRadius: 1).fill(Palette.project(model.project(session.projectId)?.color))
                    .frame(width: 2.5, height: max(3, CGFloat(span.end - span.start) / 60 * hour)).offset(y: CGFloat(span.start) / 60 * hour)
                    .help("\(model.zone.hhmm(session.start))–\(model.zone.hhmm(session.end)) \(session.title)")
            }
            ForEach(blocks.indices.sorted { blocks[$0].start < blocks[$1].start }.compactMap { at in Placed(blocks[at]) { entries[$0].0.id } }) { placed in
                    let block = placed.block, i = placed.entry
                    let width = (geo.size.width - 4) / CGFloat(block.lanes), height = CGFloat(block.end - block.start) / 60 * hour - 2
                    Group {
                        switch entries[i].0 {
                        case .event(let event):
                            EventBlock(event: event, width: width, height: height, faded: dragged == event.entryKey, open: $open, day: day) { grab(event, day, $0, $1, $2) }
                        case .session(let session): SessionBlock(session: session, height: height)
                        }
                    }
                    .frame(width: width - 2, height: height)
                    .offset(x: 3 + CGFloat(block.lane) * width, y: CGFloat(block.start) / 60 * hour + 1)
            }
        }
    }
}

enum SessionPlacing {
    /// A session of ten minutes or more that nothing on the calendar already says is a block of its own.
    static func standsAlone(_ session: FocusSession, until now: Date, among events: [Event]) -> Bool {
        let end = min(session.end, max(now, session.start))
        guard end.timeIntervalSince(session.start) >= 600 else { return false }
        guard let item = session.itemId else { return true }
        return !events.contains { event in
            guard event.itemId == item, event.status == .confirmed, let from = event.start, let to = event.end else { return false }
            return from < end && to > session.start
        }
    }
}

/// An event or a time block on the time axis, tinted with its project's colour.
private struct EventBlock: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let event: Event
    let width: CGFloat
    let height: CGFloat
    let faded: Bool
    @Binding var open: String?
    let day: Day
    let grab: (Bool, DragGesture.Value, Bool) -> Void

    private var key: String { "\(event.entryKey)|\(day)" }
    /// The name comes first: the time, the repeat mark and the checkbox go as the block narrows.
    private var narrow: Bool { width < 62 }
    private var tight: Bool { width < 96 }

    var body: some View {
        let color = event.habitId != nil && event.projectId == nil ? Palette.purpleNS : Palette.projectNS(model.project(event.projectId)?.color)
        let tentative = event.status == .tentative, task = event.isTask && !tentative, short = height < 32, movable = event.movable(model.zone)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(alignment: .top, spacing: 5) {
            if task && !tight {
                Checkbox(on: event.itemDone == true, disabled: event.habitDate.map { $0 > model.today.description } ?? false, color: Color(nsColor: color), size: 12, label: L("item.complete", event.title)) { await model.toggle(event) }
                    .padding(.top, short ? 1 : 2)
            }
            VStack(alignment: .leading, spacing: 0) {
                if short && !narrow {
                    // The time only where all of it fits beside the title.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) { name; Text(time).font(.app(10.5)).opacity(0.8) }.fixedSize()
                        name
                    }
                } else {
                    name
                }
                if !short && !tight { Text(time).font(.app(10.5)).opacity(0.8).lineLimit(1) }
                if height > 76, !event.location.isEmpty, !narrow { Text(event.location).font(.app(10.5)).opacity(0.8).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .padding(.leading, narrow ? 7 : task && !tight ? 5 : 9).padding(.trailing, narrow ? 0 : 4).padding(.top, short ? 1 : 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: short ? .leading : .topLeading)
        .foregroundStyle(Palette.ink(color))
        .background(Palette.wash(color, tentative ? 0.05 : task ? 0.12 : 0.2), in: shape)
        .overlay(alignment: .leading) { if !tentative && (!task || tight) { Capsule().fill(Color(nsColor: color)).frame(width: narrow ? 2 : 3).padding(.vertical, 3).padding(.leading, narrow ? 2 : 3) } }
        .overlay { if tentative { shape.strokeBorder(Color(nsColor: color).opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) } else if open == key { shape.strokeBorder(Color(nsColor: color), lineWidth: 1.5) } }
        .opacity(faded ? 0.35 : event.status == .leaving || event.itemDone == true ? 0.5 : 1)
        .contentShape(Rectangle())
        .onTapGesture { open = key }
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("viewport")).onChanged { grab(false, $0, false) }.onEnded { grab(false, $0, true) }, isEnabled: movable)
        .overlay(alignment: .bottom) {
            if movable {
                Color.clear.frame(height: min(7, height / 3)).contentShape(Rectangle())
                    .pointerStyle(.frameResize(position: .bottom))
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("viewport")).onChanged { grab(true, $0, false) }.onEnded { grab(true, $0, true) })
            }
        }
        .contextMenu { EntryMenu(event: event, nav: nav) { open = key } }
        .popover(isPresented: Binding(get: { open == key }, set: { if !$0 && open == key { open = nil } }), arrowEdge: day.weekdayIndex > 3 ? .leading : .trailing) {
            EntryPopover(event: event) { open = nil }.accountEnvironment(model)
        }
        .help(event.title)
        .accessibilityElement(children: .contain).accessibilityLabel("\(event.title) \(time)").accessibilityAction { open = key }
        .accessibilityIdentifier("block-\(event.title)")
    }

    /// A narrow block has nothing but its name, which takes every line there is.
    private var name: some View {
        Text(event.habitId != nil && !tight ? "↻ \(event.title)" : event.title).font(.app(narrow ? 10.5 : 12, event.status == .tentative ? .medium : .semibold))
            .strikethrough(event.status == .leaving || event.itemDone == true)
            .lineLimit(height < 32 ? 1 : narrow ? max(1, Int((height - 5) / 13)) : height > 60 ? 3 : 1)
    }

    private var time: String {
        guard let start = event.start, let end = event.end else { return "" }
        let nextDay = model.zone.day(of: end.addingTimeInterval(-1)) > model.zone.day(of: start)
        return "\(model.zone.hhmm(start))–\(nextDay ? L("cal.nextDay") : "")\(model.zone.hhmm(end))" + (event.status == .tentative ? L("cal.pendingMark") : "")
    }
}

/// The context menu of an entry on the calendar.
struct EntryMenu: View {
    let event: Event
    let nav: Navigator
    let show: () -> Void

    var body: some View {
        let model = Services.shared.model
        Button(M("item.open"), action: show)
        if event.isTask && event.status == .confirmed {
            Button(event.itemDone == true ? M("item.reopen") : M("item.finish")) { Task { await model.toggle(event) } }
                .disabled(event.habitDate.map { $0 > model.today.description } ?? false)
        }
        if let id = event.itemId, event.status == .confirmed {
            Button(L("focus.start")) { Task { if let item = try? await model.api.item(id) { await model.startFocus(on: item, nav) } } }.disabled(event.itemDone == true)
            Divider()
            Button(M("cal.unschedule")) { Task { _ = await model.write { try await $0.unscheduleItem(id) } } }
        } else if event.habitId == nil, event.status == .confirmed, !event.readonly {
            Divider()
            // Undone with ⌘Z, like every change.
            Button(L("event.delete"), role: .destructive) {
                Task { if case .success = await model.write({ try await $0.deleteEvent(event.id) }) { nav.hud = M("event.deleted", event.title) } }
            }
        }
    }
}

/// What was done where nothing was planned. Clicking it files the session.
private struct SessionBlock: View {
    @Environment(AppModel.self) private var model
    let session: FocusSession
    let height: CGFloat
    @State private var open = false

    var body: some View {
        let color = Palette.projectNS(model.project(session.projectId)?.color), shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Button { open = true } label: {
            HStack(alignment: .top, spacing: 4) {
                TomatoMark(filled: session.completed, size: 12).padding(.top, 1)
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.title.isEmpty ? L("focus.free") : session.title).font(.app(11.5, .medium)).lineLimit(1)
                    if height >= 32 { Text("\(model.zone.hhmm(session.start))–\(model.zone.hhmm(session.end))").font(.app(10.5)).opacity(0.8).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5).padding(.top, height < 32 ? 1 : 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: height < 32 ? .leading : .topLeading)
            .foregroundStyle(Palette.ink(color))
            .background(Palette.wash(color, 0.04), in: shape)
            .overlay(shape.strokeBorder(Color(nsColor: color).opacity(0.4), lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .trailing) { FilingPopover(session: session).accountEnvironment(model) }
    }
}

/// All-day events over the columns they cover.
private struct AllDayStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let days: [Day]
    let events: [Event]
    @State private var open: String?

    var body: some View {
        let bars = AllDayLayout.rows(events.compactMap { event in event.startDate.flatMap { start in event.endDate.map { (start, max(start, $0)) } } }, days: days)
        let dated = events.filter { $0.startDate != nil && $0.endDate != nil }
        if let rows = bars.map(\.row).max() {
            let content = GeometryReader { geo in
                let column = (geo.size.width - TimeGrid.gutter - 10) / CGFloat(days.count)
                Text(L("cal.allDay")).font(.app(10.5)).foregroundStyle(Palette.label2).frame(width: TimeGrid.gutter - 8, height: 20, alignment: .trailing)
                ForEach(bars, id: \.index) { bar in
                    let event = dated[bar.index], color = Palette.projectNS(model.project(event.projectId)?.color)
                    Text(event.title).font(.app(11.5, .semibold)).lineLimit(1).strikethrough(event.status == .leaving)
                        .padding(.horizontal, 7)
                        .frame(width: CGFloat(bar.last - bar.first + 1) * column - 5, height: 19, alignment: .leading)
                        .foregroundStyle(Palette.ink(color))
                        .background(Palette.wash(color, event.status == .tentative ? 0.06 : 0.22), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { open = event.entryKey }
                        .contextMenu { EntryMenu(event: event, nav: nav) { open = event.entryKey } }
                        .popover(isPresented: Binding(get: { open == event.entryKey }, set: { if !$0 && open == event.entryKey { open = nil } }), arrowEdge: .bottom) { EntryPopover(event: event) { open = nil }.accountEnvironment(model) }
                        .help(event.title)
                        .offset(x: TimeGrid.gutter + CGFloat(bar.first) * column + 3, y: CGFloat(bar.row) * 21)
                }
            }
            .frame(height: CGFloat(rows + 1) * 21)
            Group { if rows > 4 { ScrollView { content }.frame(height: 105) } else { content } }.padding(.vertical, 4)
        }
    }
}

/// Bars over the days they cover, each in the first row that is free.
enum AllDayLayout {
    struct Bar: Equatable {
        let index: Int
        let first: Int
        let last: Int
        let row: Int
    }

    static func rows(_ spans: [(Day, Day)], days: [Day]) -> [Bar] {
        guard let from = days.first, let to = days.last else { return [] }
        var ends: [Int] = [], out: [Bar] = []
        let sorted = spans.enumerated().filter { $0.element.0 <= to && $0.element.1 >= from }.sorted { ($0.element.0, $1.element.1, $0.offset) < ($1.element.0, $0.element.1, $1.offset) }
        for (index, span) in sorted.map({ ($0.offset, $0.element) }) {
            let first = max(0, from.days(until: span.0)), last = min(days.count - 1, from.days(until: span.1))
            let row = ends.firstIndex { $0 < first } ?? ends.count
            if row == ends.count { ends.append(last) } else { ends[row] = last }
            out.append(Bar(index: index, first: first, last: last, row: row))
        }
        return out
    }
}
