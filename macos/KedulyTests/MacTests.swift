import XCTest
@testable import Keduly

final class MacTests: XCTestCase {
    private let monday = Day(year: 2026, month: 10, day: 12)

    // MARK: Dragging on the time axis

    func testDraggingSnapsAndStaysInsideTheDay() {
        let origin = TimeGrid.Slot(day: monday, start: 600, end: 660)
        let tuesday = monday.adding(days: 1)
        XCTAssertEqual(TimeGrid.landing(.move, origin: origin, day: tuesday, minutes: 727, grab: 20, length: 60), .init(day: tuesday, start: 705, end: 765))
        XCTAssertEqual(TimeGrid.landing(.move, origin: origin, day: monday, minutes: 5, grab: 30, length: 60), .init(day: monday, start: 0, end: 60))
        XCTAssertEqual(TimeGrid.landing(.move, origin: origin, day: monday, minutes: 1440, grab: 0, length: 60), .init(day: monday, start: 1380, end: 1440))
    }

    func testResizingKeepsTheDayAndAMinimum() {
        let origin = TimeGrid.Slot(day: monday, start: 600, end: 660)
        XCTAssertEqual(TimeGrid.landing(.resize, origin: origin, day: monday.adding(days: 2), minutes: 702, grab: 58, length: 60), .init(day: monday, start: 600, end: 705))
        XCTAssertEqual(TimeGrid.landing(.resize, origin: origin, day: monday, minutes: 100, grab: 58, length: 60), .init(day: monday, start: 600, end: 615))
        XCTAssertEqual(TimeGrid.landing(.resize, origin: origin, day: monday, minutes: 1440, grab: 0, length: 60).end, 1440)
    }

    func testDrawingAnEventWorksInBothDirections() {
        let origin = TimeGrid.Slot(day: monday, start: 600, end: 615)
        XCTAssertEqual(TimeGrid.landing(.create, origin: origin, day: monday, minutes: 688, grab: 0, length: 0), .init(day: monday, start: 600, end: 690))
        XCTAssertEqual(TimeGrid.landing(.create, origin: origin, day: monday, minutes: 541, grab: 0, length: 0), .init(day: monday, start: 540, end: 615))
        XCTAssertEqual(TimeGrid.landing(.create, origin: origin, day: monday, minutes: 600, grab: 0, length: 0), origin)
    }

    func testEveryLaneIsDrawnWithoutALimit() {
        let blocks = DayLayout.layout(Array(repeating: .init(start: 600, end: 660), count: 5), minMinutes: 20, maxLanes: nil)
        XCTAssertEqual(blocks.count, 5)
        XCTAssertEqual(Set(blocks.map(\.lane)), [0, 1, 2, 3, 4])
        XCTAssertTrue(blocks.allSatisfy { $0.lanes == 5 })
    }

    func testAllDayEventsShareRows() {
        let week = (0..<7).map { monday.adding(days: $0) }
        let bars = AllDayLayout.rows([(monday.adding(days: -2), monday.adding(days: 1)), (monday.adding(days: 1), monday.adding(days: 3)), (monday.adding(days: 2), monday.adding(days: 9)), (monday.adding(days: 8), monday.adding(days: 9))], days: week)
        XCTAssertEqual(bars, [.init(index: 0, first: 0, last: 1, row: 0), .init(index: 1, first: 1, last: 3, row: 1), .init(index: 2, first: 2, last: 6, row: 0)])
    }

    func testISOWeeks() {
        XCTAssertEqual(Day(year: 2026, month: 12, day: 31).isoWeek, 53)
        XCTAssertEqual(Day(year: 2026, month: 1, day: 1).isoWeek, 1)
        XCTAssertEqual(Day(year: 2027, month: 1, day: 7).isoWeek, 1)
    }

    // MARK: Selection and places

    @MainActor
    private func navigator(_ count: Int) throws -> Navigator {
        let nav = Navigator()
        nav.visible = try (0..<count).map { try item("item\($0)") }
        return nav
    }

    private func item(_ id: String) throws -> Item {
        let json = """
        {"id":"\(id)","project_id":null,"heading_id":null,"title":"\(id)","notes":"","estimate_minutes":null,"planned_date":null,"evening":false,"due_date":null,"due_time":null,
        "important":false,"status":"open","completed_at":null,"position":0,"block":null,"suggestion":null,"focus":{"tomatoes":0,"minutes":0},
        "created_by":{"kind":"user","name":""},"created_at":"2026-10-13T07:30:00Z","updated_at":"2026-10-13T07:30:00Z"}
        """
        return try APIClient.decodeBody(Data(json.utf8))
    }

    @MainActor
    func testArrowsAndShiftExtendFromTheAnchor() throws {
        let nav = try navigator(5)
        XCTAssertEqual(nav.move(1, extending: false), "item0")
        _ = nav.move(1, extending: false)
        _ = nav.move(1, extending: true)
        _ = nav.move(1, extending: true)
        XCTAssertEqual(nav.selection, ["item1", "item2", "item3"])
        _ = nav.move(-1, extending: true)
        XCTAssertEqual(nav.selection, ["item1", "item2"])
        nav.click("item4", extending: false, toggling: true)
        nav.click("item1", extending: false, toggling: true)
        XCTAssertEqual(nav.selected.map(\.id), ["item2", "item4"])
    }

    @MainActor
    func testCommandsStayAwayWhileACardIsOpen() throws {
        let nav = try navigator(2)
        nav.click("item0", extending: false, toggling: false)
        XCTAssertFalse(nav.canAct, "not while the list has no focus")
        nav.listFocused = true
        XCTAssertTrue(nav.canAct)
        nav.open("item0")
        XCTAssertFalse(nav.canAct)
        nav.list = .today
        XCTAssertNil(nav.openItem)
        XCTAssertTrue(nav.selection.isEmpty)
    }

    @MainActor
    func testAnItemThatLeavesTheListIsNoLongerOpen() throws {
        let nav = try navigator(3)
        nav.listFocused = true
        nav.open("item1")
        nav.nowShows(nav.visible)
        XCTAssertEqual(nav.openItem, "item1")
        nav.nowShows(nav.visible.filter { $0.id != "item1" })
        XCTAssertNil(nav.openItem)
        nav.click("item0", extending: false, toggling: false)
        XCTAssertTrue(nav.canAct)
    }

    @MainActor
    func testAPlaceSurvivesBeingStored() {
        let nav = Navigator()
        nav.list = .project("abc")
        nav.mode = .calendar
        nav.span = .month
        let other = Navigator()
        other.place = nav.place
        XCTAssertEqual(other.list, .project("abc"))
        XCTAssertEqual(other.mode, .calendar)
        XCTAssertEqual(other.span, .month)
        other.place = "nonsense"
        XCTAssertEqual(other.mode, .calendar)
    }

    func testAnOccurrenceMovesWithinItsOwnWeekAndZone() throws {
        let shanghai = Zone(TimeZone(identifier: "Asia/Shanghai")!), tokyo = Zone(TimeZone(identifier: "Asia/Tokyo")!)
        // A habit of the evening before, already moved from the 12th to the 15th.
        let moved = try occurrence(plan: "2026-10-15", at: "2026-10-15T01:00:00Z")
        let range = moved.movable(in: tokyo)
        XCTAssertEqual(range.lowerBound, shanghai.start(of: monday))
        XCTAssertEqual(shanghai.day(of: range.upperBound), monday.adding(days: 7))
        XCTAssertEqual(moved.clock(shanghai), "09:00")
        XCTAssertEqual(try occurrence(plan: "2026-10-12", at: "2026-10-12T16:00:00Z").clock(shanghai), L("cal.nextDay") + "00:00")
    }

    private func occurrence(plan: String, at: String) throws -> HabitOccurrence {
        let json = """
        {"habit_id":"h","date":"2026-10-12","plan_date":"\(plan)","title":"h","notes":"","project_id":null,"timezone":"Asia/Shanghai","time":"00:00","day_offset":1,
        "duration_minutes":15,"scheduled_at":"\(at)","end_at":null,"remind_at":null,"status":"open","completed_at":null,"skip_reason":""}
        """
        return try APIClient.decodeBody(Data(json.utf8))
    }

    func testATimerThatRanOutIsStillAnnounced() {
        let due = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(FocusAlerts.ranOut(due, now: due.addingTimeInterval(0.3)))
        XCTAssertFalse(FocusAlerts.ranOut(due, now: due.addingTimeInterval(-60)))
        XCTAssertFalse(FocusAlerts.ranOut(nil, now: due))
    }

    func testTheServerRecognisesTheMac() {
        XCTAssertTrue(APIClient.userAgent.contains("Macintosh"))
    }
}
