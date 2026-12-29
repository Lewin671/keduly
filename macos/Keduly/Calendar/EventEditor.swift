import SwiftUI

/// A new event, or an existing one to change or delete. Instances of a series are read-only.
struct EventEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let event: Event?
    var done: (() -> Void)?
    @State private var title: String
    @State private var allDay: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var startDay: Day
    @State private var endDay: Day
    @State private var projectId: String?
    @State private var location: String
    @State private var notes: String
    @State private var error: String?
    @State private var deleting: Event?
    @FocusState private var naming: Bool

    init(event: Event?, day: Day, slot: (start: Date, end: Date)? = nil, done: (() -> Void)? = nil) {
        let model = Services.shared.model, zone = model.zone
        self.event = event
        self.done = done
        // A new event without a slot: the next full hour of the day, one hour long.
        let minutes = day == model.today ? min(23 * 60, (zone.minutes(of: model.serverNow) / 60 + 1) * 60) : 9 * 60
        let from = event?.start ?? slot?.start ?? zone.date(on: event?.startDate ?? day, minutes: minutes)
        let to = event?.end ?? slot?.end ?? zone.calendar.date(byAdding: .hour, value: 1, to: from) ?? from
        let days = EventDates.allDay(start: from, end: to, zone: zone)
        _title = State(initialValue: event?.title ?? "")
        _allDay = State(initialValue: event?.allDay ?? false)
        _start = State(initialValue: from)
        _end = State(initialValue: to)
        _startDay = State(initialValue: event?.startDate ?? days.lowerBound)
        _endDay = State(initialValue: event?.endDate ?? days.upperBound)
        _projectId = State(initialValue: event?.projectId)
        _location = State(initialValue: event?.location ?? "")
        _notes = State(initialValue: event?.notes ?? "")
    }

    private var readonly: Bool { event?.readonly == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(L("event.new"), text: $title).textFieldStyle(.plain).font(.app(17, .semibold)).focused($naming).onSubmit { Task { await save() } }
            TextField(L("event.location"), text: $location).textFieldStyle(.plain).font(.app(13))
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    label(L("cal.allDay"))
                    Toggle("", isOn: Binding(get: { allDay }, set: { switchAllDay($0) })).labelsHidden().toggleStyle(.switch).controlSize(.mini).accessibilityLabel(L("cal.allDay"))
                }
                GridRow { label(L("field.start")); picker(L("field.start"), start: true) }
                GridRow { label(L("field.end")); picker(L("field.end"), start: false) }
                GridRow {
                    label(L("field.project"))
                    Picker("", selection: $projectId) {
                        Text(L("project.none")).tag(String?.none)
                        ForEach(model.projects) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .labelsHidden().accessibilityLabel(L("field.project"))
                }
            }
            Divider()
            TextField(L("item.notes"), text: $notes, axis: .vertical).textFieldStyle(.plain).font(.app(13)).lineLimit(2...8)
            if let error { Text(error).font(.app(12)).foregroundStyle(Palette.red) } else if readonly { Text(L("event.recurringNote")).font(.app(12)).foregroundStyle(Palette.label2) }
            if !readonly {
                HStack {
                    if let event { Button(L("common.delete"), role: .destructive) { deleting = event } }
                    Spacer()
                    if done == nil { Button(L("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction) }
                    AsyncButton(event == nil ? L("common.add") : L("common.save")) { await save() }
                        .keyboardShortcut(.defaultAction).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .disabled(readonly)
        .padding(16)
        .onAppear { naming = event == nil }
        .deleteAlert({ (_: Event) in L("event.deleteAsk") }, text: M("delete.undoable"), item: $deleting) { event in
            if case .success = await model.write({ try await $0.deleteEvent(event.id) }) { close() }
        }
    }

    private func label(_ text: String) -> some View { Text(text).font(.app(12)).foregroundStyle(Palette.label2) }

    @ViewBuilder private func picker(_ title: String, start isStart: Bool) -> some View {
        if allDay {
            DatePicker("", selection: Binding(
                get: { model.zone.date(on: isStart ? startDay : endDay, minutes: 720) },
                set: { date in
                    let day = model.zone.day(of: date)
                    if isStart {
                        endDay = day.adding(days: max(0, startDay.days(until: endDay)))
                        startDay = day
                    } else { endDay = max(startDay, day) }
                }
            ), displayedComponents: .date).labelsHidden().frame(width: 108).accessibilityLabel(title)
        } else {
            let time = Binding(get: { isStart ? start : end }, set: { date in
                if isStart {
                    // Moving the start keeps the length.
                    end = date.addingTimeInterval(max(300, end.timeIntervalSince(start)))
                    start = date
                } else { end = max(start, date) }
            })
            HStack(spacing: 6) {
                // Wider than they ask for: with a locale of their own they cut the last digit.
                DatePicker("", selection: time, displayedComponents: .date).frame(width: 108)
                DatePicker("", selection: time, displayedComponents: .hourAndMinute).frame(width: 72)
            }
            .labelsHidden().accessibilityElement(children: .contain).accessibilityLabel(title)
        }
    }

    /// The other pair of pickers takes over from what was being edited, not from what was loaded.
    private func switchAllDay(_ on: Bool) {
        if on {
            let days = EventDates.allDay(start: start, end: end, zone: model.zone)
            startDay = days.lowerBound
            endDay = days.upperBound
        } else {
            (start, end) = EventDates.timed(days: startDay...max(startDay, endDay), previousStart: start, previousEnd: end, zone: model.zone)
        }
        allDay = on
    }

    private func close() { if let done { done() } else { dismiss() } }

    private func save() async {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !readonly else { return }
        var patch = EventPatch()
        if name != event?.title { patch.title = .set(name) }
        if projectId != event?.projectId { patch.projectId = Patch(projectId) }
        if location != event?.location ?? "" { patch.location = .set(location) }
        if notes != event?.notes ?? "" { patch.notes = .set(notes) }
        if allDay != event?.allDay ?? false { patch.allDay = .set(allDay) }
        if allDay {
            if event?.allDay != true || startDay != event?.startDate || endDay != event?.endDate {
                patch.startDate = .set(startDay)
                patch.endDate = .set(endDay)
            }
        } else if event?.allDay != false || start != event?.start || end != event?.end {
            patch.start = .set(start)
            patch.end = .set(end)
        }
        let body = patch, id = event?.id
        switch await model.write(inline: true, { api in
            if let id { return try await api.updateEvent(id, body) }
            return try await api.createEvent(body)
        }) {
        case .success: close()
        case .failure(let failure): error = failure.message
        }
    }
}
