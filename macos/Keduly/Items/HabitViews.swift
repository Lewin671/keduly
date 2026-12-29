import SwiftUI

/// The habits due on a page's day, under their heading.
struct HabitSection: View {
    let records: [HabitOccurrence]
    var showProject = true

    var body: some View {
        if !records.isEmpty {
            SectionHeader(L("habit.heading"), count: "\(records.filter { $0.status == "done" }.count)/\(records.count)") {
                Image(systemName: "repeat").font(.app(12, .semibold)).foregroundStyle(Palette.purple)
            }
            HabitRows(records: records, showProject: showProject)
        }
    }
}

struct HabitRows: View {
    let records: [HabitOccurrence]
    var showProject = true

    var body: some View { ForEach(records) { HabitRow(record: $0, showProject: showProject) } }
}

private struct HabitRow: View {
    @Environment(AppModel.self) private var model
    let record: HabitOccurrence
    let showProject: Bool
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        let project = model.project(record.projectId), done = record.status == "done", quiet = done || record.status == "skipped"
        HStack(alignment: .top, spacing: 10) {
            Checkbox(on: done, skipped: record.status == "skipped", disabled: record.status == "future", color: project.map { Palette.project($0.color) } ?? Palette.purple,
                     label: L("item.complete", record.title)) {
                _ = await model.write { try await $0.recordHabit(record, .init(status: done ? "open" : "done")) }
            }
            .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).font(.app(13.5)).foregroundStyle(quiet ? Palette.label2 : Palette.label).strikethrough(done).lineLimit(2)
                HStack(spacing: 4) {
                    Image(systemName: "repeat").font(.app(9, .medium))
                    if showProject, let project {
                        ColorDot(color: Palette.project(project.color), size: 7)
                        Text(project.name).lineLimit(1)
                    }
                    if record.durationMinutes > 0 { Text(Format.dur(record.durationMinutes)) }
                    if ["skipped", "missed", "future"].contains(record.status) { Text(L("habit." + record.status)) }
                }
                .font(.app(11.5)).foregroundStyle(Palette.label2)
            }
            Spacer(minLength: 8)
            Text(record.clock(model.zone)).font(.app(12)).monospacedDigit().foregroundStyle(Palette.label2).padding(.top, 1)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(hovering ? Palette.fill.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { open = true }
        .accessibilityAction { open = true }
        .popover(isPresented: $open, arrowEdge: .trailing) { OccurrencePopover(record: record) { open = false }.accountEnvironment(model) }
    }
}

extension HabitOccurrence {
    /// Where it may be moved to: its own date and the seven days after it, in the zone of its rule.
    func movable(in account: Zone) -> ClosedRange<Date> {
        let zone = TimeZone(identifier: timezone).map(Zone.init) ?? account, day = Day(date) ?? zone.day(of: Date())
        return zone.start(of: day)...zone.start(of: day.adding(days: 8)).addingTimeInterval(-60)
    }

    /// Its time of day; one that belongs to the evening before says so.
    func clock(_ zone: Zone) -> String {
        guard let scheduledAt else { return time }
        // One moved to another day is listed under that day.
        let next = dayOffset == 1 && zone.day(of: scheduledAt).description > planDate
        return (next ? L("cal.nextDay") : "") + zone.hhmm(scheduledAt)
    }
}

/// The habits: a week at a time, one row each with its seven days.
struct HabitsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @Environment(\.openSettings) private var openSettings
    @State private var loader = Loader<Content>()
    @State private var back = 0
    @State private var showPaused = false

    private struct Content: Sendable {
        let habits: [Habit]
        let records: [HabitOccurrence]
    }

    private var days: [Day] { (0..<7).map { model.today.adding(days: back * 7 - 6 + $0) } }

    var body: some View {
        ListPage(failed: loader.failed, items: [], retry: load) {
            PageTitle(text: L("habit.heading")) { Image(systemName: "repeat").font(.app(19)).foregroundStyle(Palette.purple) } trailing: { week }
            if let content = loader.value {
                let active = content.habits.filter { !$0.paused }, paused = content.habits.filter(\.paused)
                if content.habits.isEmpty {
                    Blank(title: L("habit.emptyTitle"), text: M("habit.emptyTip"))
                } else {
                    let ids = Set(active.map(\.id)), past = content.records.filter { ids.contains($0.habitId) && $0.status != "future" }
                    let skipped = past.filter { $0.status == "skipped" }.count
                    Text(L("habit.summary7d", past.filter { $0.status == "done" }.count, past.count) + (skipped > 0 ? M("habit.skippedCount", skipped) : "")).font(.app(13)).foregroundStyle(Palette.label2).padding(.bottom, 10)
                    if !HabitNotifications.enabled && active.contains(where: { $0.reminderMinutes != nil }) {
                        HStack {
                            Text(L("habit.remindBanner")).foregroundStyle(Palette.label2)
                            Button(L("habit.toSettings")) { openSettings() }.buttonStyle(.link)
                        }
                        .font(.app(12)).padding(.bottom, 10)
                    }
                    let lookup = Dictionary(content.records.map { ($0.habitId + $0.planDate, $0) }, uniquingKeysWith: { a, _ in a })
                    ForEach(active) { habit in
                        HabitStrip(habit: habit, days: days, records: days.map { lookup[habit.id + $0.description] })
                        Divider()
                    }
                    if !paused.isEmpty {
                        DisclosureGroup(L("habit.pausedCount", paused.count), isExpanded: $showPaused) {
                            ForEach(paused) { habit in
                                HStack {
                                    Text(habit.title).foregroundStyle(Palette.label2)
                                    Text(HabitFormat.summary(habit, project: nil)).font(.app(11.5)).foregroundStyle(Palette.label3)
                                    Spacer()
                                    Button(L("habit.rules")) { nav.sheet = .habit(habit) }
                                    AsyncButton(L("habit.resume")) {
                                        var body = HabitWrite(habit)
                                        body.paused = false
                                        let resumed = body
                                        _ = await model.write { try await $0.saveHabit(habit.id, resumed) }
                                    }
                                }
                                .controlSize(.small).padding(.vertical, 4)
                            }
                        }
                        .font(.app(13)).padding(.top, 16)
                    }
                }
            } else if !loader.failed {
                Waiting()
            }
        }
        .task(id: "\(model.dataVersion) \(back)") { await load() }
    }

    private var week: some View {
        HStack(spacing: 2) {
            Button { back -= 1 } label: { Image(systemName: "chevron.left") }.accessibilityLabel(L("habit.prevWeek"))
            Button(back == 0 ? L("habit.thisWeek") : "\(days[0].month)/\(days[0].day)–\(days[6].month)/\(days[6].day)") { back = 0 }
            Button { back += 1 } label: { Image(systemName: "chevron.right") }.disabled(back >= 0).accessibilityLabel(L("habit.nextWeek"))
        }
        .controlSize(.small)
    }

    private func load() async {
        let from = days[0].description, to = days[6].description
        await loader.load(model) { api in
            async let habits = api.habits()
            async let records = api.habitOccurrences(from: from, to: to, plan: true)
            return Content(habits: try await habits, records: try await records)
        }
    }
}

private struct HabitStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let habit: Habit
    let days: [Day]
    let records: [HabitOccurrence?]

    var body: some View {
        let project = model.project(habit.projectId), color = project.map { Palette.project($0.color) } ?? Palette.purple
        let past = records.compactMap { $0 }.filter { $0.status != "future" }
        HStack(spacing: 12) {
            Button { nav.sheet = .habit(habit) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    ColorDot(color: color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(habit.title).font(.app(14, .medium)).lineLimit(2)
                        HStack(spacing: 4) {
                            Text(HabitFormat.summary(habit, project: project)).lineLimit(1)
                            if habit.reminderMinutes != nil { Image(systemName: "bell").font(.app(9)) }
                        }
                        .font(.app(11.5)).foregroundStyle(Palette.label2)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(L("habit.editRules"))
            Text("\(past.filter { $0.status == "done" }.count)/\(past.count)").font(.app(12, .medium)).monospacedDigit().foregroundStyle(Palette.label2)
            HStack(spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 4) {
                        Text(Format.weekdayLetters[day.weekdayIndex]).font(.app(10, day == model.today ? .bold : .regular)).foregroundStyle(day == model.today ? Palette.tint : Palette.label3)
                        if let record = records[index] {
                            HabitDot(record: record, color: color, title: "\(habit.title) \(Format.dayLabel(day, today: model.today))")
                        } else {
                            Circle().fill(Palette.label3).frame(width: 3, height: 3).frame(width: 24, height: 24)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 12)
    }
}

private struct HabitDot: View {
    @Environment(AppModel.self) private var model
    let record: HabitOccurrence
    let color: Color
    let title: String
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            ZStack {
                switch record.status {
                case "done":
                    Circle().fill(color)
                    Image(systemName: "checkmark").font(.app(10, .bold)).foregroundStyle(.white)
                case "skipped":
                    Circle().strokeBorder(Palette.label3, style: StrokeStyle(lineWidth: 1.3, dash: [3, 2.5]))
                    Rectangle().fill(Palette.label2).frame(width: 8, height: 1.5)
                case "missed": Circle().fill(Palette.fill).strokeBorder(Palette.label3.opacity(0.6), lineWidth: 1)
                case "future": Circle().strokeBorder(Palette.label3.opacity(0.5), lineWidth: 1)
                default: Circle().fill(color.opacity(0.12)).strokeBorder(color, lineWidth: 1.6)
                }
            }
            .frame(width: 24, height: 24).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(L("habit." + record.status))")
        .help(L("habit." + record.status))
        .popover(isPresented: $open, arrowEdge: .bottom) { OccurrencePopover(record: record) { open = false }.accountEnvironment(model) }
    }
}

/// One day of a habit: done, skipped, moved, or done at another time.
struct OccurrencePopover: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let record: HabitOccurrence
    let close: () -> Void
    private let week: ClosedRange<Date>
    @State private var at: Date
    @State private var actual: Date

    init(record: HabitOccurrence, close: @escaping () -> Void) {
        self.record = record
        self.close = close
        let model = Services.shared.model, now = model.serverNow
        week = record.movable(in: model.zone)
        _at = State(initialValue: record.scheduledAt ?? min(max(now, week.lowerBound), week.upperBound))
        _actual = State(initialValue: record.completedAt ?? now)
    }

    var body: some View {
        let done = record.status == "done", skipped = record.status == "skipped", future = record.status == "future"
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).font(.app(15, .semibold))
                Text(detail).font(.app(12)).foregroundStyle(Palette.label2)
            }
            HStack {
                if skipped || done {
                    AsyncButton(L(done ? "habit.undoDone" : "habit.undoSkip")) { await save(.init(status: "open")) }
                } else {
                    AsyncButton(L("habit.skip")) { await save(.init(status: "skipped")) }.disabled(future)
                }
                if !done { AsyncButton(L("habit.markDone")) { await save(.init(status: "done")) }.buttonStyle(.borderedProminent).disabled(future) }
            }
            Divider()
            Grid(alignment: .leading, verticalSpacing: 8) {
                GridRow {
                    Text(L("habit.move"))
                    DatePicker("", selection: $at, in: week).labelsHidden()
                    AsyncButton(L("common.save")) { await save(.init(scheduledAt: at)) }
                }
                if !future {
                    GridRow {
                        Text(L("habit.actual"))
                        DatePicker("", selection: $actual, in: ...model.serverNow).labelsHidden()
                        AsyncButton(L("common.save")) { await save(.init(status: "done", completedAt: actual)) }
                    }
                }
            }
            .font(.app(12)).controlSize(.small)
            AsyncButton(L("habit.editRules")) {
                guard let habit = try? await model.api.habits().first(where: { $0.id == record.habitId }) else { return }
                close()
                nav.sheet = .habit(habit)
            }
            .buttonStyle(.link)
        }
        .padding(16)
        .frame(width: 350)
    }

    private var detail: String {
        [model.project(record.projectId)?.name, Day(record.planDate).map { Format.dayLabel($0, today: model.today) }, record.clock(model.zone),
         record.durationMinutes > 0 ? Format.dur(record.durationMinutes) : nil, L("habit." + record.status)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func save(_ body: HabitRecordWrite) async {
        if case .success = await model.write({ try await $0.recordHabit(record, body) }) { close() }
    }
}

/// Finds the occurrence behind a block of the calendar.
struct OccurrenceLookup: View {
    @Environment(AppModel.self) private var model
    let habit: String
    let date: String
    let close: () -> Void
    @State private var loader = Loader<[HabitOccurrence]>()

    var body: some View {
        Group {
            if let record = loader.value?.first(where: { $0.habitId == habit }) {
                OccurrencePopover(record: record, close: close)
            } else if loader.failed || loader.value != nil {
                Text(L("habit.loadFailed")).padding(20)
            } else {
                ProgressView().controlSize(.small).padding(30)
            }
        }
        .task { let date = date; await loader.load(model) { try await $0.habitOccurrences(from: date, to: date) } }
    }
}

/// The rule of a habit.
struct HabitEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let habit: Habit?
    @State private var draft: HabitWrite
    @State private var timed: Bool
    @State private var minutes: Int
    @State private var error: String?

    init(habit: Habit?) {
        self.habit = habit
        let draft = HabitWrite(habit)
        _draft = State(initialValue: draft)
        _timed = State(initialValue: !draft.time.isEmpty)
        _minutes = State(initialValue: Zone.minutes(ofClock: draft.time) ?? 8 * 60)
    }

    var body: some View {
        Form {
            Section {
                TextField(L("habit.title"), text: $draft.title, prompt: Text(L("habit.placeholder")))
                TextField(L("habit.notes"), text: $draft.notes, axis: .vertical).lineLimit(1...4)
                LabeledContent(L("habit.repeat")) {
                    HStack(spacing: 5) { ForEach(1...7, id: \.self) { weekday($0) } }
                }
                Picker(L("field.project"), selection: $draft.projectId) {
                    Text(L("project.none")).tag(String?.none)
                    ForEach(model.projects) { Text($0.name).tag(String?.some($0.id)) }
                }
            }
            Section {
                Toggle(L("habit.setTime"), isOn: $timed.animation())
                if timed {
                    DatePicker(L("habit.time"), selection: Binding(get: { model.zone.date(on: model.today, minutes: minutes) }, set: { minutes = model.zone.minutes(of: $0) }), displayedComponents: .hourAndMinute)
                    Picker(L("habit.duration"), selection: $draft.durationMinutes) {
                        ForEach(Set([0, 15, 30, 45, 60, draft.durationMinutes]).sorted(), id: \.self) { Text($0 == 0 ? L("habit.pointInTime") : Format.dur($0)).tag($0) }
                    }
                    Toggle(L("habit.nextDay"), isOn: Binding(get: { draft.dayOffset == 1 }, set: { draft.dayOffset = $0 ? 1 : 0 }))
                    Picker(L("habit.reminder"), selection: $draft.reminderMinutes) {
                        Text(L("habit.noReminder")).tag(Int?.none)
                        Text(L("habit.onTime")).tag(Int?.some(0))
                        ForEach(Set([5, 15, 30] + [draft.reminderMinutes ?? 0]).subtracting([0]).sorted(), id: \.self) { Text(L("habit.minutesBefore", $0)).tag(Int?.some($0)) }
                    }
                }
            } footer: {
                if let error { Text(error).foregroundStyle(Palette.red) } else { Text(L(habit == nil ? "habit.startsToday" : "habit.tomorrow")).foregroundStyle(Palette.label2) }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            HStack {
                if let habit {
                    AsyncButton(L(habit.paused ? "habit.resumeHabit" : "habit.pauseHabit")) {
                        var body = HabitWrite(habit)
                        body.paused.toggle()
                        await send(body)
                    }
                    .padding(.leading, 20).padding(.bottom, 12)
                }
                SheetButtons(title: L("common.save"), disabled: draft.title.trimmingCharacters(in: .whitespaces).isEmpty) { await save() }
            }
        }
        .frame(width: 460, height: timed ? 520 : 390)
    }

    private func weekday(_ day: Int) -> some View {
        let on = draft.weekdays.contains(day)
        return Button {
            // At least one day stays.
            if !on { draft.weekdays = (draft.weekdays + [day]).sorted() } else if draft.weekdays.count > 1 { draft.weekdays.removeAll { $0 == day } }
        } label: {
            Text(Format.weekdayLetters[day - 1]).font(.app(12, on ? .semibold : .regular)).foregroundStyle(on ? .white : Palette.label)
                .frame(width: 24, height: 24).background(on ? Palette.tint : Palette.fill2, in: Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(L("habit.day\(day)")).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func save() async {
        var body = draft
        body.title = body.title.trimmingCharacters(in: .whitespacesAndNewlines)
        body.time = timed ? Zone.hhmm(minutes) : ""
        if !timed {
            body.durationMinutes = 0
            body.dayOffset = 0
            body.reminderMinutes = nil
        }
        await send(body)
    }

    private func send(_ body: HabitWrite) async {
        let id = habit?.id
        switch await model.write(inline: true, { try await $0.saveHabit(id, body) }) {
        case .success: dismiss()
        case .failure(let failure): error = failure.message
        }
    }
}
