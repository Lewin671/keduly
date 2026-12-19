import SwiftUI
import UserNotifications

struct HabitsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var habits: [Habit] = []
    @State private var records: [HabitOccurrence] = []
    @State private var editor: Habit?
    @State private var selectedOccurrence: HabitOccurrence?
    @State private var weekOffset = 0
    @State private var showPaused = false
    @State private var loaded = false
    @State private var failed = false
    @State private var remindersEnabled = HabitNotifications.enabled

    private var weekDays: [Day] {
        let end = model.today.adding(days: weekOffset * 7)
        let start = end.adding(days: -6)
        return (0..<7).map { start.adding(days: $0) }
    }

    private var activeHabits: [Habit] { habits.filter { !$0.paused } }
    private var pausedHabits: [Habit] { habits.filter(\.paused) }

    private var recordsByHabitDay: [String: HabitOccurrence] {
        var map: [String: HabitOccurrence] = [:]
        for o in records {
            map["\(o.habitId)|\(o.planDate)"] = o
        }
        return map
    }

    private var activeHabitIds: Set<String> { Set(activeHabits.map(\.id)) }

    private var weekStats: (done: Int, total: Int) {
        let relevant = records.filter { activeHabitIds.contains($0.habitId) && $0.status != "future" }
        return (relevant.filter { $0.status == "done" }.count, relevant.count)
    }

    private var needsReminderNotice: Bool {
        !remindersEnabled && activeHabits.contains { $0.reminderMinutes != nil }
    }

    var body: some View {
        Screen(failed: failed, grouped: true, retry: load) {
            HStack(alignment: .center, spacing: 12) {
                LargeTitle(L("habit.heading"))
                Spacer(minLength: 8)
                if !habits.isEmpty {
                    weekCapsule
                }
            }

            if !habits.isEmpty {
                let days = weekDays
                let stats = weekStats
                Text("\(rangeLabel(days)) · \(L("habit.summary7d", stats.done, stats.total))")
                    .font(.app(13))
                    .foregroundStyle(Palette.label2)
                    .padding(.bottom, 14)
            }

            if needsReminderNotice {
                GroupCard {
                    Button { router.push(.settings) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "bell.slash")
                                .font(.app(15))
                                .foregroundStyle(Palette.orange)
                            Text(L("habit.remindBanner"))
                                .font(.app(14))
                                .foregroundStyle(Palette.label)
                                .lineLimit(2)
                            Spacer(minLength: 8)
                            Text(L("habit.toSettings"))
                                .font(.app(14, .medium))
                                .foregroundStyle(Palette.tint)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 14)
            }

            if habits.isEmpty && loaded && !failed {
                Blank(title: L("habit.emptyTitle"), text: L("habit.emptyTip"))
            } else {
                let lookup = recordsByHabitDay
                let days = weekDays

                if !activeHabits.isEmpty {
                    GroupCard {
                        ForEach(Array(activeHabits.enumerated()), id: \.element.id) { index, habit in
                            HabitCardRow(
                                habit: habit,
                                days: days,
                                lookup: lookup,
                                last: index == activeHabits.count - 1,
                                onEdit: { editor = habit },
                                onSelect: { selectedOccurrence = $0 }
                            )
                        }
                    }
                }

                if !pausedHabits.isEmpty {
                    GroupCard {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { showPaused.toggle() }
                        } label: {
                            HStack(spacing: 8) {
                                Text(L("habit.pausedCount", pausedHabits.count))
                                    .font(.app(15, .medium))
                                    .foregroundStyle(Palette.label2)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.app(12, .semibold))
                                    .foregroundStyle(Palette.label3)
                                    .rotationEffect(.degrees(showPaused ? 90 : 0))
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 46)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showPaused {
                            ForEach(Array(pausedHabits.enumerated()), id: \.element.id) { index, habit in
                                Divider().padding(.leading, 16)
                                PausedHabitRow(
                                    habit: habit,
                                    onEdit: { editor = habit },
                                    onResume: {
                                        var payload = HabitWrite(habit)
                                        payload.paused = false
                                        let body = payload
                                        _ = await model.write { try await $0.saveHabit(habit.id, body) }
                                        await load()
                                    }
                                )
                                .padding(.bottom, index == pausedHabits.count - 1 ? 2 : 0)
                            }
                        }
                    }
                    .padding(.top, 16)
                }
            }
        }
        .navigationTitle(L("habit.heading"))
        .environment(\.timeZone, model.zone.timeZone)
        .task(id: "\(model.dataVersion)-\(weekOffset)") {
            _ = await HabitNotifications.reconcilePermission()
            remindersEnabled = HabitNotifications.enabled
            await load()
        }
        .sheet(item: $editor) { HabitEditor(habit: $0) }
        .sheet(item: $selectedOccurrence) { HabitOccurrenceEditor(occurrence: $0) }
    }

    private var weekCapsule: some View {
        HStack(spacing: 0) {
            Button { weekOffset -= 1 } label: {
                Image(systemName: "chevron.left")
                    .font(.app(12, .semibold))
                    .foregroundStyle(Palette.label)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("habit.prevWeek"))

            Button { weekOffset = 0 } label: {
                Text(weekOffset == 0 ? L("habit.thisWeek") : shortRangeLabel(weekDays))
                    .font(.app(13, .medium))
                    .foregroundStyle(Palette.label)
                    .padding(.horizontal, 6)
                    .frame(minHeight: 30)
            }
            .buttonStyle(.plain)

            Button { weekOffset += 1 } label: {
                Image(systemName: "chevron.right")
                    .font(.app(12, .semibold))
                    .foregroundStyle(Palette.label)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("habit.nextWeek"))
        }
        .padding(.horizontal, 2)
        .background(Palette.fill, in: Capsule())
    }

    private func rangeLabel(_ days: [Day]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        if first.month == last.month {
            return "\(first.month)月\(first.day)日–\(last.day)日"
        }
        return "\(first.month)月\(first.day)日–\(last.month)月\(last.day)日"
    }

    private func shortRangeLabel(_ days: [Day]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        if first.month == last.month { return "\(first.month)/\(first.day)–\(last.day)" }
        return "\(first.month)/\(first.day)–\(last.month)/\(last.day)"
    }

    private func load() async {
        let days = weekDays
        guard let first = days.first, let last = days.last else { return }
        do {
            async let h = model.api.habits()
            async let r = model.api.habitOccurrences(from: first.description, to: last.description, plan: true)
            habits = try await h
            records = try await r
            failed = false
            loaded = true
            model.noteReach(true)
        } catch is CancellationError {
        } catch APIError.unauthenticated {
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            loaded = true
            if let api = error as? APIError, api == .network || api == .timeout { model.noteReach(false) }
        }
    }
}

private struct HabitCardRow: View {
    @Environment(AppModel.self) private var model
    let habit: Habit
    let days: [Day]
    let lookup: [String: HabitOccurrence]
    let last: Bool
    let onEdit: () -> Void
    let onSelect: (HabitOccurrence) -> Void

    private var project: Project? { model.project(habit.projectId) }
    private var accentColor: Color {
        project.map { Palette.project($0.color) } ?? Palette.purple
    }

    private var stats: (done: Int, total: Int) {
        let list = days.compactMap { lookup["\(habit.id)|\($0.description)"] }.filter { $0.status != "future" }
        return (list.filter { $0.status == "done" }.count, list.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onEdit) {
                HStack(alignment: .top, spacing: 10) {
                    ColorDot(color: accentColor, size: 9)
                        .padding(.top, 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(habit.title)
                            .font(.app(16, .medium))
                            .foregroundStyle(Palette.label)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(HabitFormat.summary(habit, project: project))
                            .font(.app(13))
                            .foregroundStyle(Palette.label2)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 5) {
                        Text("\(stats.done)/\(stats.total)")
                            .font(.app(13, .medium))
                            .monospacedDigit()
                            .foregroundStyle(Palette.label2)
                        Image(systemName: "chevron.right")
                            .font(.app(12, .semibold))
                            .foregroundStyle(Palette.label3)
                    }
                    .padding(.top, 3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 0) {
                let letters = Format.weekdayLetters
                ForEach(days, id: \.self) { day in
                    let isToday = day == model.today
                    let occ = lookup["\(habit.id)|\(day.description)"]
                    VStack(spacing: 5) {
                        Text(letters[day.weekdayIndex])
                            .font(.app(11, isToday ? .semibold : .regular))
                            .foregroundStyle(isToday ? Palette.tint : Palette.label3)
                        if let occ {
                            Button { onSelect(occ) } label: {
                                HabitDot(status: occ.status, color: accentColor, isToday: isToday)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(habit.title) \(Format.dayLabel(day, today: model.today)) \(L("habit.\(occ.status)"))")
                        } else {
                            Circle()
                                .fill(Palette.label3.opacity(0.4))
                                .frame(width: 4, height: 4)
                                .frame(width: 28, height: 28)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            if !last { Divider().padding(.leading, 16) }
        }
    }
}

private struct HabitDot: View {
    let status: String
    let color: Color
    let isToday: Bool

    var body: some View {
        ZStack {
            switch status {
            case "done":
                Circle().fill(color)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            case "skipped":
                Circle()
                    .strokeBorder(Palette.label3, style: StrokeStyle(lineWidth: 1.4, dash: [3, 2.5]))
                Rectangle()
                    .fill(Palette.label2)
                    .frame(width: 9, height: 1.6)
            case "missed":
                Circle().fill(Palette.fill)
                Circle().strokeBorder(Palette.label3.opacity(0.6), lineWidth: 1.2)
            case "future":
                Circle().strokeBorder(Palette.label3.opacity(0.45), lineWidth: 1.2)
            default: // open
                Circle().fill(isToday ? color.opacity(0.12) : .clear)
                Circle().strokeBorder(color.opacity(isToday ? 0.9 : 0.65), lineWidth: 1.6)
            }
        }
        .frame(width: 26, height: 26)
        .frame(width: 34, height: 28)
        .contentShape(Rectangle())
    }
}

private struct PausedHabitRow: View {
    @Environment(AppModel.self) private var model
    let habit: Habit
    let onEdit: () -> Void
    let onResume: () async -> Void

    var body: some View {
        let project = model.project(habit.projectId)
        HStack(spacing: 10) {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.title)
                        .font(.app(15, .medium))
                        .foregroundStyle(Palette.label2)
                        .lineLimit(1)
                    Text(HabitFormat.summary(habit, project: project))
                        .font(.app(12))
                        .foregroundStyle(Palette.label3)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            AsyncButton(action: onResume) {
                Text(L("habit.resume"))
                    .font(.app(13, .medium))
                    .foregroundStyle(Palette.tint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Palette.fill, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct HabitOccurrenceRows: View {
    @Environment(AppModel.self) private var model
    let records: [HabitOccurrence]
    var showProject = true
    @State private var selected: HabitOccurrence?

    var body: some View {
        ForEach(records) { o in
            let project = model.project(o.projectId)
            let checkColor = project.map { Palette.project($0.color) } ?? Palette.purple
            let isDone = o.status == "done"
            let isSkipped = o.status == "skipped"
            let isFuture = o.status == "future"

            HStack(alignment: .top, spacing: 0) {
                Checkbox(
                    on: isDone,
                    skipped: isSkipped,
                    disabled: isFuture,
                    color: checkColor,
                    label: L("item.complete", o.title)
                ) {
                    _ = await model.write {
                        try await $0.recordHabit(o, .init(status: isDone ? "open" : "done"))
                    }
                }
                .padding(.leading, -11)
                .padding(.top, -1)

                Button { selected = o } label: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(o.title)
                                .font(.app(17))
                                .foregroundStyle(isDone || isSkipped ? Palette.label2 : Palette.label)
                                .strikethrough(isDone, color: Palette.label2)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            metaLine(o, project: project)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let clock = clockLabel(o) {
                            Text(clock)
                                .font(.app(13))
                                .monospacedDigit()
                                .foregroundStyle(Palette.label2)
                                .padding(.top, 2)
                        }
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .overlay(alignment: .bottom) {
                Divider().padding(.leading, 33)
            }
        }
        .sheet(item: $selected) { HabitOccurrenceEditor(occurrence: $0) }
    }

    @ViewBuilder private func metaLine(_ o: HabitOccurrence, project: Project?) -> some View {
        let parts = metaParts(o, project: project)
        HStack(spacing: 5) {
            Image(systemName: "repeat")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.label2)
            if showProject, let project {
                Text("·").foregroundStyle(Palette.label3)
                ColorDot(color: Palette.project(project.color), size: 7)
                Text(project.name).lineLimit(1)
            }
            ForEach(Array(parts.enumerated()), id: \.offset) { _, text in
                Text("·").foregroundStyle(Palette.label3)
                Text(text).lineLimit(1)
            }
        }
        .font(.app(13))
        .foregroundStyle(Palette.label2)
    }

    private func metaParts(_ o: HabitOccurrence, project: Project?) -> [String] {
        var out: [String] = []
        if o.durationMinutes > 0 { out.append(Format.dur(o.durationMinutes)) }
        if o.status == "skipped" || o.status == "missed" || o.status == "future" {
            out.append(L("habit.\(o.status)"))
        }
        return out
    }

    private func clockLabel(_ o: HabitOccurrence) -> String? {
        if let at = o.scheduledAt {
            let hhmm = model.zone.hhmm(at)
            if o.dayOffset == 1 { return "次日 \(hhmm)" }
            return hhmm
        }
        guard !o.time.isEmpty else { return nil }
        return o.dayOffset == 1 ? "次日 \(o.time)" : o.time
    }
}

struct HabitEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let habit: Habit?

    @State private var bodyValue: HabitWrite
    @State private var hasTime: Bool
    @State private var clockDate: Date
    @State private var error = ""
    @State private var saving = false

    private let durationChoices = [0, 15, 30, 45, 60]

    init(habit: Habit?) {
        self.habit = habit
        let initial = HabitWrite(habit)
        _bodyValue = State(initialValue: initial)
        let timed = !initial.time.isEmpty
        _hasTime = State(initialValue: timed)
        let mins = Zone.minutes(ofClock: initial.time) ?? (8 * 60)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let base = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: mins / 60, minute: mins % 60)) ?? Date()
        _clockDate = State(initialValue: base)
    }

    private var canSave: Bool {
        !saving
            && !bodyValue.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !bodyValue.weekdays.isEmpty
    }

    private var availableDurations: [Int] {
        var set = durationChoices
        if !set.contains(bodyValue.durationMinutes) { set.append(bodyValue.durationMinutes); set.sort() }
        return set
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    GroupCard {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField(L("habit.placeholder"), text: $bodyValue.title, axis: .vertical)
                                .font(.app(20, .semibold))
                                .accessibilityIdentifier("habit-title")
                            Divider()
                            TextField(L("habit.notesPlaceholder"), text: $bodyValue.notes, axis: .vertical)
                                .font(.app(15))
                                .foregroundStyle(Palette.label2)
                                .lineLimit(2...5)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("habit.repeat"))
                            .font(.app(13, .medium))
                            .foregroundStyle(Palette.label2)
                            .padding(.leading, 4)

                        let letters = Format.weekdayLetters
                        HStack(spacing: 0) {
                            ForEach(1...7, id: \.self) { day in
                                let selected = bodyValue.weekdays.contains(day)
                                Button { toggleWeekday(day) } label: {
                                    Text(letters[day - 1])
                                        .font(.app(15, selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Palette.onTint : Palette.label)
                                        .frame(width: 36, height: 36)
                                        .background(selected ? Palette.tint : Palette.cell, in: Circle())
                                        .overlay {
                                            if !selected {
                                                Circle().strokeBorder(Palette.separator.opacity(0.45), lineWidth: 0.75)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel(L("habit.day\(day)"))
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }

                    GroupCard {
                        Toggle(L("habit.setTime"), isOn: $hasTime)
                            .font(.app(17))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .overlay(alignment: .bottom) {
                                if hasTime { Divider().padding(.leading, 16) }
                            }

                        if hasTime {
                            DatePicker(L("habit.time"), selection: $clockDate, displayedComponents: .hourAndMinute)
                                .font(.app(17))
                                .environment(\.timeZone, model.zone.timeZone)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .overlay(alignment: .bottom) { Divider().padding(.leading, 16) }

                            HStack {
                                Text(L("habit.duration")).font(.app(17))
                                Spacer()
                                Picker(L("habit.duration"), selection: $bodyValue.durationMinutes) {
                                    ForEach(availableDurations, id: \.self) { mins in
                                        Text(mins == 0 ? L("habit.pointInTime") : Format.dur(mins)).tag(mins)
                                    }
                                }
                                .labelsHidden()
                                .tint(Palette.label2)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .overlay(alignment: .bottom) { Divider().padding(.leading, 16) }

                            Toggle(L("habit.nextDay"), isOn: Binding(
                                get: { bodyValue.dayOffset == 1 },
                                set: { bodyValue.dayOffset = $0 ? 1 : 0 }
                            ))
                            .font(.app(17))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .overlay(alignment: .bottom) { Divider().padding(.leading, 16) }

                            HStack {
                                Text(L("habit.reminder")).font(.app(17))
                                Spacer()
                                Picker(L("habit.reminder"), selection: $bodyValue.reminderMinutes) {
                                    Text(L("habit.noReminder")).tag(Int?.none)
                                    Text(L("habit.onTime")).tag(Optional(0))
                                    ForEach([5, 15, 30], id: \.self) { mins in
                                        Text(L("habit.minutesBefore", mins)).tag(Optional(mins))
                                    }
                                }
                                .labelsHidden()
                                .tint(Palette.label2)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                        }
                    }

                    GroupCard {
                        HStack {
                            Text(L("field.project")).font(.app(17))
                            Spacer()
                            Picker(L("field.project"), selection: $bodyValue.projectId) {
                                Text(L("project.none")).tag(String?.none)
                                ForEach(model.projects) { p in
                                    Text(p.name).tag(Optional(p.id))
                                }
                            }
                            .labelsHidden()
                            .tint(Palette.label2)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                    }

                    Text(L(habit == nil ? "habit.startsToday" : "habit.tomorrow"))
                        .font(.app(13))
                        .foregroundStyle(Palette.label2)
                        .padding(.horizontal, 4)

                    if !error.isEmpty {
                        Text(error)
                            .font(.app(14))
                            .foregroundStyle(Palette.red)
                            .padding(.horizontal, 4)
                    }

                    if let existing = habit {
                        GroupCard {
                            AsyncButton {
                                await togglePause(existing)
                            } label: {
                                Text(L(existing.paused ? "habit.resumeHabit" : "habit.pauseHabit"))
                                    .font(.app(17, .medium))
                                    .foregroundStyle(existing.paused ? Palette.tint : Palette.orange)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(Palette.grouped)
            .navigationTitle(L(habit == nil ? "habit.new" : "habit.rules"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.save")) { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                if let mins = Zone.minutes(ofClock: bodyValue.time) {
                    clockDate = model.zone.date(on: model.today, minutes: mins)
                } else {
                    clockDate = model.zone.date(on: model.today, minutes: 8 * 60)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func toggleWeekday(_ day: Int) {
        if bodyValue.weekdays.contains(day) {
            guard bodyValue.weekdays.count > 1 else { return }
            bodyValue.weekdays.removeAll { $0 == day }
        } else {
            bodyValue.weekdays.append(day)
            bodyValue.weekdays.sort()
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        var payload = bodyValue
        payload.title = payload.title.trimmingCharacters(in: .whitespacesAndNewlines)
        payload.weekdays.sort()
        if hasTime {
            payload.time = model.zone.hhmm(clockDate)
        } else {
            payload.time = ""
            payload.durationMinutes = 0
            payload.dayOffset = 0
            payload.reminderMinutes = nil
        }
        let body = payload
        let id = habit?.id
        Task {
            let result = await model.write(inline: true) { try await $0.saveHabit(id, body) }
            saving = false
            switch result {
            case .success:
                dismiss()
            case .failure(let failure):
                error = failure.status == 400 ? failure.message : L("habit.saveFailed")
            }
        }
    }

    private func togglePause(_ existing: Habit) async {
        var payload = HabitWrite(existing)
        payload.paused.toggle()
        let body = payload
        let result = await model.write(inline: true) { try await $0.saveHabit(existing.id, body) }
        switch result {
        case .success:
            dismiss()
        case .failure(let failure):
            error = failure.status == 400 ? failure.message : L("habit.saveFailed")
        }
    }
}

struct HabitOccurrenceEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let occurrence: HabitOccurrence

    @State private var at: Date
    @State private var actual: Date
    @State private var editingHabit: Habit?

    init(occurrence: HabitOccurrence) {
        self.occurrence = occurrence
        _at = State(initialValue: occurrence.scheduledAt ?? Date())
        _actual = State(initialValue: occurrence.completedAt ?? Date())
    }

    private var project: Project? { model.project(occurrence.projectId) }
    private var checkColor: Color { project.map { Palette.project($0.color) } ?? Palette.purple }
    private var isDone: Bool { occurrence.status == "done" }
    private var isSkipped: Bool { occurrence.status == "skipped" }
    private var isFuture: Bool { occurrence.status == "future" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 2) {
                        Checkbox(
                            on: isDone,
                            skipped: isSkipped,
                            disabled: isFuture,
                            color: checkColor,
                            label: L("item.complete", occurrence.title)
                        ) {
                            await save(.init(status: isDone ? "open" : "done"))
                        }
                        .padding(.leading, -11)
                        .padding(.top, -5)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(occurrence.title)
                                .font(.app(22, .bold))
                                .foregroundStyle(Palette.label)
                            Text(subtitle)
                                .font(.app(14))
                                .foregroundStyle(Palette.label2)
                        }
                    }

                    actionButtons

                    GroupCard {
                        VStack(spacing: 0) {
                            HStack {
                                DatePicker(L("habit.move"), selection: $at)
                                    .font(.app(15))
                                    .environment(\.timeZone, model.zone.timeZone)
                                AsyncButton {
                                    await save(.init(scheduledAt: at))
                                } label: {
                                    Text(L("common.save"))
                                        .font(.app(14, .semibold))
                                        .foregroundStyle(Palette.tint)
                                }
                                .buttonStyle(.plain)
                                .padding(.leading, 8)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            if !isFuture {
                                Divider().padding(.leading, 16)
                                HStack {
                                    DatePicker(L("habit.actual"), selection: $actual, in: ...Date())
                                        .font(.app(15))
                                        .environment(\.timeZone, model.zone.timeZone)
                                    AsyncButton {
                                        await save(.init(status: "done", completedAt: actual))
                                    } label: {
                                        Text(L("common.save"))
                                            .font(.app(14, .semibold))
                                            .foregroundStyle(Palette.tint)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, 8)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                        }
                    }

                    GroupCard {
                        AsyncButton {
                            if let all = try? await model.api.habits(),
                               let match = all.first(where: { $0.id == occurrence.habitId }) {
                                editingHabit = match
                            }
                        } label: {
                            GroupRow(title: L("habit.editRules"), chevron: true, last: true) {
                                Image(systemName: "repeat")
                                    .font(.app(16, .medium))
                                    .foregroundStyle(Palette.purple)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Palette.grouped)
            .navigationTitle(L("habit.history"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.done")) { dismiss() }.fontWeight(.semibold)
                }
            }
            .sheet(item: $editingHabit) { HabitEditor(habit: $0) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder private var actionButtons: some View {
        if isDone {
            AsyncButton(L("habit.undoDone")) {
                await save(.init(status: "open"))
            }
            .buttonStyle(CapsuleButtonStyle(primary: false, height: 44))
        } else if isSkipped {
            HStack(spacing: 10) {
                AsyncButton(L("habit.undoSkip")) {
                    await save(.init(status: "open"))
                }
                .buttonStyle(CapsuleButtonStyle(primary: false, height: 44))

                AsyncButton(L("habit.markDone")) {
                    await save(.init(status: "done"))
                }
                .buttonStyle(CapsuleButtonStyle(primary: true, height: 44))
                .disabled(isFuture)
            }
        } else {
            HStack(spacing: 10) {
                AsyncButton(L("habit.skip")) {
                    await save(.init(status: "skipped"))
                }
                .buttonStyle(CapsuleButtonStyle(primary: false, height: 44))
                .disabled(isFuture)

                AsyncButton(L("habit.markDone")) {
                    await save(.init(status: "done"))
                }
                .buttonStyle(CapsuleButtonStyle(primary: true, height: 44))
                .disabled(isFuture)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let project { parts.append(project.name) }
        if let day = Day(occurrence.planDate) {
            parts.append(Format.dayLabel(day, today: model.today))
        }
        if let at = occurrence.scheduledAt {
            parts.append(model.zone.hhmm(at))
        } else if !occurrence.time.isEmpty {
            parts.append(occurrence.dayOffset == 1 ? "次日 \(occurrence.time)" : occurrence.time)
        }
        if occurrence.durationMinutes > 0 {
            parts.append(Format.dur(occurrence.durationMinutes))
        }
        parts.append(L("habit.\(occurrence.status)"))
        return parts.joined(separator: " · ")
    }

    private func save(_ value: HabitRecordWrite) async {
        if case .success = await model.write({ try await $0.recordHabit(occurrence, value) }) {
            dismiss()
        }
    }
}

struct HabitOccurrenceSheet: View {
    @Environment(AppModel.self) private var model
    let id: String
    let date: String
    @State private var value: HabitOccurrence?
    @State private var failed = false

    var body: some View {
        Group {
            if let value {
                HabitOccurrenceEditor(occurrence: value)
            } else if failed {
                Text(L("habit.loadFailed"))
                    .font(.app(15))
                    .foregroundStyle(Palette.label2)
                    .padding()
            } else {
                ProgressView()
            }
        }
        .task {
            do {
                value = try await model.api.habitOccurrences(from: date, to: date).first { $0.habitId == id }
                failed = value == nil
            } catch {
                failed = true
            }
        }
    }
}

private enum HabitFormat {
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
