import SwiftUI

/// What can be done to one or several items at once, shared by menus, keys and drops.
extension AppModel {
    @discardableResult
    func change(_ items: [Item], _ patch: ItemPatch) async -> Bool {
        let ids = items.map(\.id)
        guard !ids.isEmpty else { return false }
        let result = await write { api in for id in ids { _ = try await api.updateItem(id, patch) } }
        if case .success = result { return true }
        return false
    }

    /// Ticks everything, or unticks when everything is done already.
    func toggle(_ items: [Item]) async {
        let shown = items.map(current)
        if shown.count == 1 { return await toggle(shown[0]) }
        await change(shown, ItemPatch(status: .set(shown.allSatisfy(\.isDone) ? .open : .done)))
    }

    /// A day without a time, or no day at all. A time block is removed first: left in place, the
    /// calendar would keep the old appointment.
    func plan(_ items: [Item], on day: Day?, evening: Bool = false) async {
        _ = await write { api in
            for item in items {
                if item.block != nil { _ = try await api.unscheduleItem(item.id) }
                _ = try await api.updateItem(item.id, ItemPatch(plannedDate: Patch(day), evening: .set(evening)))
            }
        }
    }

    /// Puts items on the calendar one after the other.
    func schedule(_ items: [Item], at start: Date) async {
        let calendar = zone.calendar
        _ = await write { api in
            var from = start
            for item in items {
                let to = calendar.date(byAdding: .minute, value: item.blockMinutes, to: from) ?? from
                _ = try await api.scheduleItem(item.id, start: from, end: to)
                from = to
            }
        }
    }

    /// A heading belongs to a project, so moving an item leaves its heading behind.
    func move(_ items: [Item], to project: String?) async {
        await change(items.filter { $0.projectId != project }, ItemPatch(projectId: Patch(project), headingId: .clear))
    }

    func delete(_ items: [Item]) async {
        let ids = items.map(\.id)
        _ = await write { api in for id in ids { try await api.deleteItem(id) } }
    }

    /// Ticks the item or the habit behind a block of the calendar.
    func toggle(_ event: Event) async {
        let status = event.itemDone == true ? "open" : "done"
        if let item = event.itemId {
            _ = await write { try await $0.updateItem(item, ItemPatch(status: .set(status == "done" ? .done : .open))) }
        } else if let habit = event.habitId, let date = event.habitDate {
            _ = await write { try await $0.recordHabit(habit, date, HabitRecordWrite(status: status)) }
        }
    }

    /// Projects by area, those without one first.
    var projectGroups: [(area: Area?, projects: [Project])] {
        let known = Set(areas.map(\.id))
        let loose = projects.filter { $0.areaId.map { !known.contains($0) } ?? true }
        return (loose.isEmpty ? [] : [(nil, loose)]) + areas.map { area in (area, projects.filter { $0.areaId == area.id }) }
    }

    func color(_ item: Item) -> Color { Palette.project(project(item.projectId)?.color) }

    /// Starts a tomato and shows it.
    func startFocus(on item: Item?, _ nav: Navigator) async {
        let id = item?.id
        if focus?.session?.itemId != id || focus?.state == .idle || focus?.state == .rest {
            guard await focusAction({ try await $0.startFocus(itemId: id) }) else { return }
        }
        nav.showTimer()
    }

    /// Starts what the timer page would start: the item picked there, or the first of today.
    func startPicked(_ nav: Navigator) async {
        switch nav.focusPick {
        case .free: await startFocus(on: nil, nav)
        case .automatic: await startFocus(on: FocusPicker.candidates(try? await api.today()).first, nav)
        case .item(let id):
            let item = try? await api.item(id)
            if let item, !item.isDone { await startFocus(on: item, nav) } else { await startFocus(on: FocusPicker.candidates(try? await api.today()).first, nav) }
        }
    }
}

extension Item {
    /// How long a block for the item is when nobody says: the estimate, or half an hour.
    var blockMinutes: Int { max(15, estimateMinutes ?? 30) }
}

/// `⌘Z` over the server's activity log: the last change the user made since the app was opened.
@MainActor
final class UndoLog {
    private var since = Date()
    private var undone: [String] = []
    /// The user's latest change when something was last undone. A newer one ends what can be redone.
    private var latest: String?
    private var busy = false

    func undo(_ model: AppModel, _ nav: Navigator) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        // The log has the server's times: the same span back from the server's present.
        let since = model.serverNow.addingTimeInterval(-Date().timeIntervalSince(since))
        guard let mine = await changes(model), let last = mine.first(where: { $0.undoable && !$0.undone && $0.createdAt >= since }) else {
            nav.hud = M("undo.nothing")
            return
        }
        if case .success = await model.write({ try await $0.undoActivity(last.id) }) {
            if latest != mine.first?.id { undone = [] }
            latest = mine.first?.id
            undone.append(last.id)
            nav.hud = M("undo.done", last.summary)
        }
    }

    func redo(_ model: AppModel, _ nav: Navigator) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if !undone.isEmpty, let mine = await changes(model) {
            if mine.first?.id != latest { undone = [] }
            // Some may have been redone in the activity list or on another device.
            undone.removeAll { id in mine.first { $0.id == id }?.undone != true }
        }
        guard let id = undone.last else {
            nav.hud = M("undo.nothingToRedo")
            return
        }
        switch await model.write({ try await $0.redoActivity(id) }) {
        case .success(let activity):
            undone.removeAll { $0 == id }
            nav.hud = M("undo.redone", activity.summary)
        // What stands in its way will not go away by asking again.
        case .failure(let failure): if failure.status == 409 { undone.removeAll { $0 == id } }
        }
    }

    /// The session ended: what comes next is another one's.
    func forget() {
        since = Date()
        undone = []
        latest = nil
    }

    private func changes(_ model: AppModel) async -> [Activity]? {
        try? await model.api.activity(cursor: nil).activities.filter { $0.actor.kind == .user }
    }
}
