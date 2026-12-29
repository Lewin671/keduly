import AppKit
import Foundation
import Observation

enum Mode: String, CaseIterable {
    case items, calendar, focus

    var title: String {
        switch self {
        case .items: return L("mode.items")
        case .calendar: return L("mode.cal")
        case .focus: return L("mode.focus")
        }
    }
}

/// A list of the items mode. The raw value is how a window remembers where it was.
enum ListRoute: Hashable, RawRepresentable {
    case matrix, today, upcoming, all, inbox, habits, done
    case project(String)

    static let smart: [ListRoute] = [.matrix, .today, .upcoming, .all, .inbox, .habits, .done]

    init?(rawValue: String) {
        if rawValue.hasPrefix("p:") { self = .project(String(rawValue.dropFirst(2))); return }
        guard let match = Self.smart.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = match
    }

    var rawValue: String {
        switch self {
        case .matrix: return "matrix"
        case .today: return "today"
        case .upcoming: return "upcoming"
        case .all: return "all"
        case .inbox: return "inbox"
        case .habits: return "habits"
        case .done: return "done"
        case .project(let id): return "p:" + id
        }
    }
}

enum CalendarSpan: String, CaseIterable {
    case day, week, month, year

    func step(_ day: Day, _ by: Int) -> Day {
        switch self {
        case .day: return day.adding(days: by)
        case .week: return day.adding(days: by * 7)
        case .month: return day.adding(months: by)
        case .year: return day.adding(months: by * 12)
        }
    }
}

enum FocusPage: Hashable { case timer, stats }

/// What the next tomato is for.
enum FocusPick: Equatable {
    /// Nothing chosen yet: the first of today's items, or free focus when there is none.
    case automatic
    case item(String)
    case free
}

/// What a new item starts with, depending on where it is added.
struct NewItemContext: Hashable {
    var projectId: String?
    var headingId: String?
    var today = false
}

enum Sheet: Identifiable, Hashable {
    case newProject(area: String?)
    case editProject(Project)
    case newEvent(Day)
    case habit(Habit?)
    case name(NameRequest)

    var id: Self { self }
}

/// Something with only a name, to be created or renamed.
enum NameRequest: Hashable {
    case newArea
    case renameArea(Area)
    case newHeading(project: String)
    case renameHeading(Heading)
}

/// Where one window is: its mode, its list, what is selected and open in it.
@MainActor
@Observable
final class Navigator {
    var mode: Mode = .items { didSet { if mode != oldValue { closeCard(); if oldValue != .focus { beforeFocus = oldValue } } } }
    var list: ListRoute = .matrix { didSet { if list != oldValue { closeCard(); clearSelection() } } }
    var span: CalendarSpan = .week
    /// The day the calendar shows; nil follows today.
    var day: Day?
    var focusPage: FocusPage = .timer
    var focusPick: FocusPick = .automatic
    /// The running timer was put away in this window; its page no longer covers it.
    var timerCollapsed = false
    var search = "" { didSet { if search != oldValue { closeCard(); clearSelection() } } }
    var searching = false
    var showsActivity = false
    var sheet: Sheet?
    var hud: String?

    /// The items on the page, in the order they are drawn.
    var visible: [Item] = []
    var selection: Set<String> = []
    private var anchor: String?
    /// The item whose card is open.
    private(set) var openItem: String?
    /// The new item being typed, and where it goes.
    private(set) var draft: NewItemContext?
    /// The keyboard acts on the list, not on a text field.
    var listFocused = false
    /// Items whose deletion waits for a yes.
    var deleting: [Item]?

    @ObservationIgnored private var beforeFocus: Mode = .items

    // MARK: Places

    func show(_ list: ListRoute) {
        search = ""
        searching = false
        mode = .items
        self.list = list
    }

    /// Puts the keyboard in the search field of the window in front. The mark alone moves the focus only
    /// the first time, so the field is asked as well.
    func find() {
        searching = true
        if let field = searchField, field.currentEditor() == nil, !field.isHiddenOrHasHiddenAncestor { field.window?.makeFirstResponder(field) }
    }

    /// The search field has the keyboard. `searching` alone does not say so: it stays on while results are shown.
    var typingSearch: Bool { searchField?.currentEditor() != nil }

    private var searchField: NSSearchField? {
        NSApp.keyWindow?.toolbar?.items.lazy.compactMap { ($0 as? NSSearchToolbarItem)?.searchField }.first
    }

    /// A card or a draft takes the keyboard; a search with nothing typed ends there.
    private func leaveEmptySearch() {
        if search.isEmpty { searching = false }
    }

    func show(day: Day, _ span: CalendarSpan) {
        self.day = day
        self.span = span
        search = ""
        mode = .calendar
    }

    func showTimer() {
        search = ""
        focusPage = .timer
        timerCollapsed = false
        mode = .focus
    }

    func leaveTimer() {
        timerCollapsed = true
        mode = beforeFocus
    }

    // MARK: Selection

    var selected: [Item] { visible.filter { selection.contains($0.id) } }

    /// Whether a command or a bare key may act on the selected items.
    var canAct: Bool { listFocused && openItem == nil && draft == nil && !selection.isEmpty }

    func click(_ id: String, extending: Bool, toggling: Bool) {
        if openItem != id { closeCard() }
        if toggling {
            if selection.remove(id) == nil { selection.insert(id) }
            anchor = id
        } else if extending, let anchor, let a = visible.firstIndex(where: { $0.id == anchor }), let b = visible.firstIndex(where: { $0.id == id }) {
            selection = Set(visible[min(a, b)...max(a, b)].map(\.id))
        } else {
            selection = [id]
            anchor = id
        }
        lead = id
    }

    /// The end of the selection the arrows move.
    private(set) var lead: String?

    /// Returns the item to scroll to.
    func move(_ step: Int, extending: Bool) -> String? {
        guard !visible.isEmpty else { return nil }
        let next: Int
        if let lead, let at = visible.firstIndex(where: { $0.id == lead }) {
            next = min(max(at + step, 0), visible.count - 1)
        } else {
            next = step > 0 ? 0 : visible.count - 1
        }
        click(visible[next].id, extending: extending, toggling: false)
        return visible[next].id
    }

    func selectAll() { selection = Set(visible.map(\.id)) }

    func clearSelection() {
        selection = []
        anchor = nil
        lead = nil
    }

    // MARK: Cards

    func open(_ id: String) {
        draft = nil
        openItem = id
        leaveEmptySearch()
        selection = [id]
        anchor = id
        lead = id
    }

    func startDraft(_ context: NewItemContext) {
        openItem = nil
        draft = context
        leaveEmptySearch()
    }

    /// The rows the page has now. What left it is neither selected nor open any more.
    func nowShows(_ items: [Item]) {
        visible = items
        let ids = Set(items.map(\.id))
        selection.formIntersection(ids)
        if let open = openItem, !ids.contains(open) { openItem = nil }
    }

    func closeCard() {
        openItem = nil
        draft = nil
    }

    /// A new item goes where the page is: the project, today, or the inbox.
    var contextHere: NewItemContext {
        guard mode == .items, search.isEmpty else { return NewItemContext() }
        switch list {
        case .today: return NewItemContext(today: true)
        case .project(let id): return NewItemContext(projectId: id)
        default: return NewItemContext()
        }
    }

    /// What ⌘N and the "+" make here.
    func addHere(today: Day) {
        switch mode {
        case .calendar where search.isEmpty: sheet = .newEvent(span == .day ? day ?? today : today)
        case .items where list == .habits && search.isEmpty: sheet = .habit(nil)
        default:
            let context = contextHere
            // These pages have no place for a new item of their own.
            if mode != .items || !search.isEmpty || list == .done || list == .upcoming { show(.inbox) }
            startDraft(context)
        }
    }

    func reset() {
        mode = .items
        list = .matrix
        search = ""
        day = nil
        sheet = nil
        visible = []
        focusPick = .automatic
        timerCollapsed = false
        clearSelection()
        closeCard()
    }

    // MARK: Restoring

    var place: String {
        get { [mode.rawValue, list.rawValue, span.rawValue].joined(separator: "|") }
        set {
            let parts = newValue.split(separator: "|").map(String.init)
            guard parts.count == 3 else { return }
            mode = Mode(rawValue: parts[0]) ?? .items
            list = ListRoute(rawValue: parts[1]) ?? .matrix
            span = CalendarSpan(rawValue: parts[2]) ?? .week
        }
    }
}
