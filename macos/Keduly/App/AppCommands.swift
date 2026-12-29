import SwiftUI

/// The menu bar. Commands act on the front window through its navigator.
struct AppCommands: Commands {
    let model: AppModel
    let undo: UndoLog
    @FocusedValue(\.navigator) private var nav
    @Environment(\.openWindow) private var openWindow

    private var ready: Bool { nav != nil && model.phase == .signedIn }
    private var canAct: Bool { ready && nav?.canAct == true }
    private var picked: [Item] { nav?.selected.map(model.current) ?? [] }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(nav?.addTitle ?? L("item.new")) { nav?.addHere(today: model.today) }.keyboardShortcut("n").disabled(!ready)
            Button(L("project.new")) { nav?.sheet = .newProject(area: nil) }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(!ready)
            Button(M("area.new")) { nav?.sheet = .name(.newArea) }.disabled(!ready)
            Divider()
            Button(M("quick.title")) { Services.shared.quickEntry.show() }.disabled(model.phase != .signedIn)
            Button(M("window.new")) { openWindow(id: "main") }.keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .undoRedo) {
            Button(M("undo.title")) { sendUndo("undo:") { nav in await undo.undo(model, nav) } }.keyboardShortcut("z")
            Button(M("undo.redo")) { sendUndo("redo:") { nav in await undo.redo(model, nav) } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button(M("search.items")) { nav?.searching = true }.keyboardShortcut("f").disabled(!ready)
        }
        SidebarCommands()
        CommandGroup(before: .toolbar) {
            ForEach(Array(Mode.allCases.enumerated()), id: \.element) { index, mode in
                Button(mode.title) {
                    nav?.search = ""
                    if mode == .focus { nav?.showTimer() } else { nav?.mode = mode }
                }
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1)))).disabled(!ready)
            }
            Divider()
            Button(L("activity.title")) { nav?.showsActivity.toggle() }.keyboardShortcut("a", modifiers: [.command, .shift]).disabled(!ready)
            Button(M("view.reload")) { Task { await model.poll(); model.reloadAll() } }.keyboardShortcut("r").disabled(!ready)
            Divider()
        }
        CommandMenu(L("mode.items")) {
            ItemMenu(items: picked, canOpen: true, shortcuts: true).disabled(!canAct)
        }
        CommandMenu(L("mode.cal")) {
            let shown = ready && nav?.mode == .calendar
            Button(M("cal.today")) { nav?.search = ""; nav?.mode = .calendar; nav?.day = nil }.keyboardShortcut("t").disabled(!ready)
            Button(M("cal.back")) { step(-1) }.keyboardShortcut("[").disabled(!shown)
            Button(M("cal.forward")) { step(1) }.keyboardShortcut("]").disabled(!shown)
            Divider()
            ForEach(Array(CalendarSpan.allCases.enumerated()), id: \.element) { index, span in
                Button(M("viewBy." + span.rawValue)) { nav?.search = ""; nav?.span = span; nav?.mode = .calendar }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .option]).disabled(!ready)
            }
        }
        CommandMenu(L("mode.focus")) { FocusCommands(model: model, nav: nav).disabled(!ready) }
        CommandGroup(replacing: .help) {
            Button(M("help.web")) { if let url = model.server { NSWorkspace.shared.open(url) } }.disabled(model.server == nil)
        }
    }

    private func step(_ by: Int) {
        guard let nav else { return }
        nav.day = nav.span.step(nav.day ?? model.today, by)
    }

    /// A text field keeps its own undo; everywhere else it is the account's.
    private func sendUndo(_ selector: String, otherwise: @escaping (Navigator) async -> Void) {
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.sendAction(Selector((selector)), to: nil, from: nil)
        } else if let nav, model.phase == .signedIn {
            Task { await otherwise(nav) }
        }
    }
}

private struct FocusCommands: View {
    let model: AppModel
    let nav: Navigator?

    var body: some View {
        let state = model.focus?.state ?? .idle
        Button(L(state == .idle ? "focus.start" : "focus.back")) {
            guard let nav else { return }
            if state == .idle { Task { await model.startPicked(nav) } } else { nav.showTimer() }
        }
        .keyboardShortcut("p", modifiers: [.command, .shift])
        Button(M("focus.startFree")) { Task { if let nav { await model.startFocus(on: nil, nav) } } }.disabled(state == .work)
        Divider()
        Button(L("focus.giveUp")) { act { try await $0.stopFocus() } }.disabled(state != .work)
        Button(L("focus.rest")) { act { try await $0.restFocus() } }.disabled(state != .over)
        Button(L("focus.skipRest")) { act { try await $0.stopFocus() } }.disabled(state != .rest)
        Divider()
        Button(L("focus.stats")) { nav?.search = ""; nav?.focusPage = .stats; nav?.mode = .focus }
    }

    private func act(_ operation: @escaping @Sendable (APIClient) async throws -> Focus) {
        Task { await model.focusAction(operation) }
    }
}

/// What can be done to items: the 事项 menu, and the context menu of a row.
struct ItemMenu: View {
    let items: [Item]
    var canOpen = false
    var shortcuts = false
    @FocusedValue(\.navigator) private var focused
    var target: Navigator?

    private var model: AppModel { Services.shared.model }
    private var nav: Navigator? { target ?? focused }

    var body: some View {
        let today = model.today
        let done = !items.isEmpty && items.allSatisfy(\.isDone)
        let important = !items.isEmpty && items.allSatisfy(\.important)
        if canOpen {
            Button(M("item.open")) { if let item = items.first { nav?.open(item.id) } }.disabled(items.count != 1)
        }
        Button(done ? M("item.reopen") : M("item.finish")) { run { await model.toggle(items) } }.shortcut(shortcuts, "k", [.command, .shift])
        Button(L("focus.start")) { if let nav, let item = items.first { run { await model.startFocus(on: item, nav) } } }
            .shortcut(shortcuts, "f", [.command, .shift])
            .disabled(items.count != 1 || done)
        Divider()
        Menu(M("item.plan")) {
            Button(L("day.today")) { run { await model.plan(items, on: today) } }
            Button(L("when.tonight")) { run { await model.plan(items, on: today, evening: true) } }
            Button(L("day.tomorrow")) { run { await model.plan(items, on: today.adding(days: 1)) } }
            Button(L("due.inAWeek")) { run { await model.plan(items, on: today.adding(days: 7)) } }
            Divider()
            Button(L("when.clear")) { run { await model.plan(items, on: nil) } }
        }
        Menu(L("field.due")) {
            Button(L("day.today")) { change(ItemPatch(dueDate: .set(today))) }
            Button(L("day.tomorrow")) { change(ItemPatch(dueDate: .set(today.adding(days: 1)))) }
            Button(L("due.inAWeek")) { change(ItemPatch(dueDate: .set(today.adding(days: 7)))) }
            Divider()
            Button(L("common.clear")) { change(ItemPatch(dueDate: .clear, dueTime: .clear)) }
        }
        Menu(L("field.estimate")) {
            ForEach(Estimates.presets, id: \.self) { minutes in
                Button(Format.dur(minutes)) { change(ItemPatch(estimateMinutes: .set(minutes))) }
            }
            Divider()
            Button(L("common.clear")) { change(ItemPatch(estimateMinutes: .clear)) }
        }
        Menu(M("item.move")) {
            ProjectChoices(selected: items.count == 1 ? items[0].projectId : "") { id in run { await model.move(items, to: id) } }
        }
        Button(important ? M("item.unimportant") : M("item.markImportant")) { change(ItemPatch(important: .set(!important))) }
            .shortcut(shortcuts, "i", [.command, .shift])
        Divider()
        Button(L("common.delete") + "…", role: .destructive) { nav?.deleting = items }.shortcut(shortcuts, .delete, .command)
    }

    private func run(_ action: @escaping () async -> Void) { Task { await action() } }
    private func change(_ patch: ItemPatch) { run { await model.change(items, patch) } }
}

private extension View {
    @ViewBuilder func shortcut(_ on: Bool, _ key: KeyEquivalent, _ modifiers: EventModifiers) -> some View {
        if on { keyboardShortcut(key, modifiers: modifiers) } else { self }
    }
}

/// The inbox and every project by area, as menu entries.
struct ProjectChoices: View {
    /// The chosen project; nil is the inbox, any other string none of them.
    let selected: String?
    var none = L("nav.inbox")
    let pick: (String?) -> Void

    var body: some View {
        let model = Services.shared.model
        choice(nil, none)
        ForEach(Array(model.projectGroups.enumerated()), id: \.offset) { _, group in
            Section(group.area?.name ?? "") {
                ForEach(group.projects) { choice($0.id, $0.name) }
            }
        }
    }

    private func choice(_ id: String?, _ name: String) -> some View {
        Toggle(name, isOn: Binding(get: { selected == id }, set: { _ in pick(id) }))
    }
}
