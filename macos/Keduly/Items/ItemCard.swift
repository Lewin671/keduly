import SwiftUI

/// An item opened in place: title, notes, the agent's suggestion, then a row of chips. Every change
/// is sent as it is made; text a moment after the typing stops.
struct ItemCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let source: Item
    /// In a popover of the calendar the card has no frame of its own.
    var framed = true
    var close: (() -> Void)?

    @State private var loaded: Item?
    @State private var title = ""
    @State private var notes = ""
    /// The text the server is known to have.
    @State private var saved: (title: String, notes: String)?
    /// Text was saved without the screens reloading, which would disturb the typing.
    @State private var savedQuietly = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case title, notes }

    private var item: Item { loaded ?? model.current(source) }

    var body: some View {
        let item = item
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Checkbox(on: item.isDone, color: model.color(item), label: L("item.complete", item.title)) {
                    await update(ItemPatch(status: .set(item.isDone ? .open : .done)))
                }
                .padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    TextField(L("item.title"), text: $title, axis: .vertical)
                        .font(.app(15, .semibold)).lineLimit(1...4)
                        .focused($focus, equals: .title)
                        .onSubmit { finish() }
                    TextField(L("item.notes"), text: $notes, axis: .vertical)
                        .font(.app(13)).foregroundStyle(Palette.label2).lineLimit(1...14)
                        .focused($focus, equals: .notes)
                }
                .textFieldStyle(.plain)
            }
            if let error { Text(error).font(.app(12)).foregroundStyle(Palette.red).padding(.leading, 26).padding(.top, 6) }
            if let suggestion = item.suggestion {
                SuggestionCard(title: L("suggest.scheduleTitle", Format.rangeLabel(start: suggestion.start, end: suggestion.end, zone: model.zone, today: model.today)),
                               reason: suggestion.reason, actor: suggestion.actor.name, id: suggestion.id)
                    .padding(.leading, 26).padding(.top, 10)
            }
            chips(item).padding(.leading, 20).padding(.top, 12)
        }
        .padding(framed ? 14 : 16)
        .background {
            if framed {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.card)
                    .shadow(color: .black.opacity(0.16), radius: 9, y: 3)
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5))
            }
        }
        // The list behind closes on a click; one between the card's controls goes back to the text.
        .contentShape(Rectangle())
        .onTapGesture { if focus == nil { focus = .title } }
        .onExitCommand { finish() }
        .background {
            Button("") { finish() }.keyboardShortcut(.return, modifiers: .command).opacity(0).accessibilityHidden(true)
        }
        .onAppear {
            take(model.current(source))
            guard framed else { return }
            focus = .title
            // A field that gets the keyboard selects its text, and one key would replace the title.
            DispatchQueue.main.async {
                guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
                editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
            }
        }
        .onDisappear {
            guard let patch = textPatch else {
                // The list still has the text it was loaded with.
                if savedQuietly { model.reloadAll() }
                return
            }
            let id = source.id
            Task { _ = await model.write { try await $0.updateItem(id, patch) } }
        }
        // What changed elsewhere shows up, except in text that is being edited.
        .task(id: model.dataVersion) {
            let id = source.id
            if let fresh = try? await model.api.item(id), !Task.isCancelled { take(fresh) }
        }
        .task(id: title + "\u{0}" + notes) {
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { await commitText() }
        }
        .accessibilityIdentifier("item-card")
    }

    private func take(_ fresh: Item) {
        loaded = fresh
        // An emptied title cannot be saved, so leaving it brings the old one back.
        if saved == nil || title == saved?.title || (focus == nil && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { title = fresh.title }
        if saved == nil || notes == saved?.notes { notes = fresh.notes }
        saved = (fresh.title, fresh.notes)
    }

    /// The text that has not been sent. A title cannot be empty.
    private var textPatch: ItemPatch? {
        guard let saved else { return nil }
        var patch = ItemPatch()
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty && text != saved.title { patch.title = .set(text) }
        if notes != saved.notes { patch.notes = .set(notes) }
        return patch.title == .unchanged && patch.notes == .unchanged ? nil : patch
    }

    private func commitText() async {
        guard let patch = textPatch else { return }
        let sent = (title: title.trimmingCharacters(in: .whitespacesAndNewlines), notes: notes)
        let id = source.id
        switch await model.write(reload: false, inline: true, { try await $0.updateItem(id, patch) }) {
        case .success(let fresh):
            loaded = fresh
            savedQuietly = true
            saved = (sent.title.isEmpty ? saved?.title ?? "" : sent.title, sent.notes)
            error = nil
        case .failure(let failure): error = failure.status == 400 ? failure.message : nil
        }
    }

    private func finish() {
        if let close { close() } else { nav.closeCard() }
    }

    private func update(_ patch: ItemPatch) async {
        let id = source.id
        switch await model.write(inline: true, { try await $0.updateItem(id, patch) }) {
        case .success(let fresh):
            loaded = fresh
            error = nil
        case .failure(let failure): error = failure.status == 400 ? failure.message : nil
        }
    }

    // MARK: Chips

    private func chips(_ item: Item) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            FlowLayout(spacing: 6) {
                WhenChip(item: item)
                DueChip(item: item, update: update)
                EstimateChip(minutes: item.estimateMinutes, spent: item.focus.minutes) { minutes in Task { await update(ItemPatch(estimateMinutes: Patch(minutes))) } }
                ProjectChip(projectId: item.projectId) { id in Task { await update(ItemPatch(projectId: Patch(id), headingId: .clear)) } }
                ImportantChip(on: item.important) { Task { await update(ItemPatch(important: .set(!item.important))) } }
            }
            // What the item is stands on the left, what can be done with it on the right.
            Spacer(minLength: 0)
            if !item.isDone {
                let running = model.focus?.session?.itemId == item.id && model.focus?.state != .idle
                Button { Task { await model.startFocus(on: item, nav); close?() } } label: {
                    Text(running ? L("focus.back") : L("focus.start")).font(.app(12, .medium)).foregroundStyle(Palette.tint)
                        .lineLimit(1).fixedSize().frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button {
                nav.deleting = [item]
            } label: { Image(systemName: "trash").font(.app(13)).foregroundStyle(Palette.label2).frame(width: 24, height: 24).contentShape(Rectangle()) }
                .buttonStyle(.plain).help(L("common.delete")).accessibilityLabel(L("common.delete"))
        }
    }
}

/// How a chip looks: an icon and words, quiet while nothing is set.
struct ChipLabel: View {
    let symbol: String
    let text: String
    var color: Color = Palette.label
    var set = false
    /// For an icon that alone carries a colour, as the orange "!" does.
    var symbolColor: Color?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.app(10.5, .medium))
                .foregroundStyle(set ? symbolColor ?? color : Palette.label2)
            Text(text).lineLimit(1).frame(maxWidth: 220).fixedSize()
        }
        .font(.app(12)).foregroundStyle(set ? color : Palette.label2)
        .padding(.horizontal, 9).frame(height: 24)
        .background(hovering ? Palette.fill2 : Palette.fill, in: Capsule())
        .contentShape(Capsule())
        .onHover { hovering = $0 }
    }
}

extension View {
    /// A menu drawn as nothing but its chip.
    func chipMenu() -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize() }
}

private struct WhenChip: View {
    @Environment(AppModel.self) private var model
    let item: Item
    @State private var open = false

    var body: some View {
        Button { open = true } label: { ChipLabel(symbol: "calendar", text: text ?? L("when.none"), set: text != nil) }
            .buttonStyle(.plain)
            .popover(isPresented: $open, arrowEdge: .bottom) { WhenPopover(item: item).accountEnvironment(model) }
    }

    private var text: String? {
        if let block = item.block { return Format.rangeLabel(start: block.start, end: block.end, zone: model.zone, today: model.today) }
        guard let planned = item.plannedDate else { return nil }
        return item.evening && planned == model.today ? L("when.tonight") : Format.dayLabel(max(planned, model.today), today: model.today)
    }
}

/// When an item will be done: a day, or a time on the calendar.
struct WhenPopover: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: Item
    @State private var day: Day
    @State private var minutes: Int
    @State private var duration: Int
    @State private var slots: [FreeSlot] = []
    /// Until a time is chosen, the first free slot of the day is proposed.
    @State private var timeChosen: Bool

    init(item: Item) {
        self.item = item
        let model = Services.shared.model
        // A time on a day that has passed is no use any more: the item is planned anew.
        let slot = item.slot.flatMap { model.zone.day(of: $0.0) >= model.today ? $0 : nil }
        _timeChosen = State(initialValue: slot != nil)
        if let (start, end) = slot {
            _day = State(initialValue: model.zone.day(of: start))
            _minutes = State(initialValue: model.zone.minutes(of: start))
            _duration = State(initialValue: max(5, Int(end.timeIntervalSince(start) / 60)))
        } else {
            _day = State(initialValue: max(item.plannedDate ?? model.today, model.today))
            // The next half hour, for a block that starts today.
            _minutes = State(initialValue: min(23 * 60, (model.zone.minutes(of: model.serverNow) / 30 + 1) * 30))
            _duration = State(initialValue: item.blockMinutes)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                quick(L("day.today"), model.today)
                quick(L("when.tonight"), model.today, evening: true)
                quick(L("day.tomorrow"), model.today.adding(days: 1))
            }
            DatePicker("", selection: Binding(get: { model.zone.date(on: day, minutes: 720) }, set: { day = model.zone.day(of: $0) }), displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().frame(maxWidth: .infinity)
            HStack {
                DatePicker("", selection: Binding(get: { model.zone.date(on: day, minutes: minutes) }, set: {
                    let chosen = model.zone.minutes(of: $0)
                    if chosen != minutes { (minutes, timeChosen) = (chosen, true) }
                }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Picker("", selection: $duration) {
                    ForEach(Set(Estimates.presets + [duration]).sorted(), id: \.self) { Text(Format.dur($0)).tag($0) }
                }
                .labelsHidden()
            }
            if !slots.isEmpty {
                Text(L("when.free")).font(.app(11)).foregroundStyle(Palette.label2)
                FlowLayout(spacing: 5) {
                    ForEach(slots.prefix(4), id: \.self) { slot in
                        Button { (minutes, timeChosen) = (model.zone.minutes(of: slot.start), true) } label: {
                            ChipLabel(symbol: "clock", text: "\(model.zone.hhmm(slot.start))–\(model.zone.hhmm(slot.end))")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack {
                if item.block != nil || item.plannedDate != nil {
                    AsyncButton(L("when.clear")) { await model.plan([item], on: nil); dismiss() }
                }
                Spacer()
                AsyncButton(M("when.dayOnly")) { await model.plan([item], on: day); dismiss() }
                AsyncButton(L("when.schedule")) { await schedule() }.keyboardShortcut(.defaultAction)
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 290)
        .task(id: "\(day)\(duration)") {
            slots = (try? await model.api.freeSlots(on: day, minutes: duration)) ?? []
            if !timeChosen, !Task.isCancelled, let first = slots.first { minutes = model.zone.minutes(of: first.start) }
        }
    }

    private func quick(_ title: String, _ day: Day, evening: Bool = false) -> some View {
        let on = item.block == nil && item.plannedDate == day && item.evening == evening
        return AsyncButton { await model.plan([item], on: day, evening: evening); dismiss() } label: {
            ChipLabel(symbol: on ? "checkmark" : evening ? "moon" : day == model.today ? "star" : "sunrise", text: title, color: Palette.tint, set: on)
        }
        .buttonStyle(.plain)
    }

    private func schedule() async {
        let start = model.zone.date(on: day, minutes: minutes), id = item.id
        // Calendar arithmetic: a block that crosses a clock change still lasts its minutes.
        let end = model.zone.calendar.date(byAdding: .minute, value: duration, to: start) ?? start
        if case .success = await model.write({ try await $0.scheduleItem(id, start: start, end: end) }) { dismiss() }
    }
}

private struct DueChip: View {
    @Environment(AppModel.self) private var model
    let item: Item
    let update: (ItemPatch) async -> Void
    @State private var picking = false

    var body: some View {
        let due = ItemText.due(item, today: model.today)
        Button { picking = true } label: {
            ChipLabel(symbol: "flag", text: due?.text ?? L("field.due"), color: due?.hot == true ? Palette.red : Palette.label, set: due != nil)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $picking, arrowEdge: .bottom) { picker.accountEnvironment(model) }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                quick(L("day.today"), 0)
                quick(L("day.tomorrow"), 1)
                quick(L("due.inAWeek"), 7)
            }
            DatePicker("", selection: Binding(
                get: { model.zone.date(on: item.dueDate ?? model.today, minutes: 720) },
                set: { date in send(ItemPatch(dueDate: .set(model.zone.day(of: date)))) }
            ), displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().frame(maxWidth: .infinity)
            if let due = item.dueDate {
                HStack {
                    Toggle(L("due.withTime"), isOn: Binding(get: { item.dueTime != nil }, set: { on in
                        send(ItemPatch(dueTime: on ? .set(model.user?.workEnd ?? "18:00") : .clear))
                    }))
                    Spacer()
                    if let minutes = item.dueTime.flatMap(Zone.minutes(ofClock:)) {
                        DatePicker("", selection: Binding(get: { model.zone.date(on: due, minutes: minutes) }, set: { send(ItemPatch(dueTime: .set(model.zone.hhmm($0)))) }),
                                   displayedComponents: .hourAndMinute).labelsHidden()
                    }
                }
                Button(L("common.clear")) { send(ItemPatch(dueDate: .clear, dueTime: .clear)); picking = false }
            }
        }
        .padding(14).frame(width: 270)
    }

    private func quick(_ title: String, _ days: Int) -> some View {
        let day = model.today.adding(days: days), on = item.dueDate == day
        return Button { send(ItemPatch(dueDate: .set(day))); picking = false } label: {
            ChipLabel(symbol: on ? "checkmark" : "flag", text: title, color: Palette.tint, set: on)
        }
        .buttonStyle(.plain)
    }

    private func send(_ patch: ItemPatch) { Task { await update(patch) } }
}

struct EstimateChip: View {
    let minutes: Int?
    var spent = 0
    var allowsCustom = true
    let pick: (Int?) -> Void
    @State private var typing = false
    @State private var custom = ""

    var body: some View {
        Menu {
            ForEach(Estimates.presets, id: \.self) { value in
                Toggle(Format.dur(value), isOn: Binding(get: { minutes == value }, set: { _ in pick(value) }))
            }
            Divider()
            if allowsCustom { Button(M("estimate.other")) { custom = minutes.map(String.init) ?? ""; typing = true } }
            if minutes != nil { Button(L("common.clear")) { pick(nil) } }
        } label: {
            ChipLabel(symbol: "clock", text: text ?? L("field.estimate"), set: text != nil)
        }
        .chipMenu()
        .popover(isPresented: $typing, arrowEdge: .bottom) {
            HStack {
                TextField(L("estimate.custom"), text: $custom).frame(width: 110).onSubmit(commit)
                Button(L("common.ok"), action: commit).disabled(Int(custom).map { $0 > 0 } != true)
            }
            .padding(12)
        }
    }

    private func commit() {
        guard let value = Int(custom), value > 0 else { return }
        pick(value)
        typing = false
    }

    private var text: String? {
        let parts = [minutes.map(Format.dur), spent > 0 ? L("focus.used", Format.span(spent)) : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct ProjectChip: View {
    @Environment(AppModel.self) private var model
    let projectId: String?
    let pick: (String?) -> Void

    var body: some View {
        let project = model.project(projectId)
        Menu { ProjectChoices(selected: projectId, pick: pick) } label: {
            ChipLabel(symbol: project == nil ? "tray" : "circle.fill", text: project?.name ?? L("nav.inbox"),
                      set: project != nil, symbolColor: project.map { Palette.project($0.color) })
        }
        .chipMenu()
    }
}

struct ImportantChip: View {
    let on: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) { ChipLabel(symbol: "exclamationmark", text: L("item.important"), set: on, symbolColor: Palette.orange) }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What an agent proposes, with its reason, and the two answers.
struct SuggestionCard: View {
    @Environment(AppModel.self) private var model
    let title: String
    let reason: String
    let actor: String
    let id: String
    var onDecided: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.app(13, .semibold))
            if !reason.isEmpty { Text(reason).font(.app(12)).foregroundStyle(Palette.label2).fixedSize(horizontal: false, vertical: true) }
            Text(actor).font(.app(11)).foregroundStyle(Palette.label3)
            HStack {
                AsyncButton(L("suggest.reject")) { if case .success = await model.write({ try await $0.rejectSuggestion(id) }) { onDecided() } }
                AsyncButton(L("suggest.accept")) { if case .success = await model.write({ try await $0.acceptSuggestion(id) }) { onDecided() } }
                    .buttonStyle(.borderedProminent).tint(Palette.tintFill)
            }
            .controlSize(.small).padding(.top, 5)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.label3, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }
}
