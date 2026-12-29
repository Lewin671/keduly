import SwiftUI

/// Every open item by importance and urgency: four boxes, two by two where there is room.
struct MatrixPage: View {
    @Environment(AppModel.self) private var model
    @State private var loader = Loader<Quadrants>()
    /// Quadrants whose every item was asked for.
    @State private var full: [QuadrantKey: [Item]] = [:]
    @State private var wide = true

    var body: some View {
        ListPage(failed: loader.failed, width: 1240, items: loader.value.map { q in QuadrantKey.allCases.flatMap { shown($0, q) } } ?? [], retry: load) {
            PageTitle(text: L("nav.matrix")) { Image(systemName: "square.grid.2x2").font(.app(20)).foregroundStyle(Palette.orange) } trailing: { EmptyView() }
            DraftSlot()
            if let quadrants = loader.value {
                if QuadrantKey.allCases.allSatisfy({ quadrants[$0].total == 0 }) {
                    Blank(title: L("all.empty"), text: M("matrix.emptyTip"))
                } else {
                    let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
                    layout { box(.do, quadrants); box(.plan, quadrants) }.padding(.bottom, 12)
                    layout { box(.quick, quadrants); box(.later, quadrants) }
                }
            } else if !loader.failed {
                Waiting()
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 760 } action: { wide = $0 }
        .task(id: model.dataVersion) { await load() }
    }

    private func shown(_ key: QuadrantKey, _ quadrants: Quadrants) -> [Item] { full[key] ?? quadrants[key].items }

    private func box(_ key: QuadrantKey, _ quadrants: Quadrants) -> some View {
        let quadrant = quadrants[key], items = shown(key, quadrants)
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(L("matrix." + key.rawValue), note: L("matrix.\(key.rawValue)Label"),
                          count: key == .plan && quadrant.unplanned > 0 ? L("matrix.unplanned", quadrant.unplanned) : String(quadrant.total), color: color(key), line: false)
                .padding(.horizontal, 8).padding(.bottom, 2)
            if items.isEmpty {
                Text(L("matrix.none")).font(.app(13)).foregroundStyle(Palette.label3).padding(.horizontal, 8).padding(.vertical, 6)
            }
            ItemRows(items: items)
            if quadrant.total > items.count {
                MoreLink(title: L("list.rest", quadrant.total - items.count)) { await expand(key) }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.box, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func color(_ key: QuadrantKey) -> Color {
        switch key {
        case .do: return Palette.red
        case .plan: return Palette.blue
        case .quick: return Palette.orange
        case .later: return Palette.label2
        }
    }

    private func load() async {
        await loader.load(model) { try await $0.matrix() }
        for key in full.keys { await expand(key) }
    }

    private func expand(_ key: QuadrantKey) async {
        if let page = try? await model.api.items(.init(quadrant: key), upTo: .max) { full[key] = page.items }
    }
}

/// Today: whether the day fits, its events as a few quiet lines, then what to do.
struct TodayPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @State private var loader = Loader<TodayResponse>()

    private struct Groups {
        var late: [Item] = [], daytime: [Item] = [], evening: [Item] = []

        init(_ today: TodayResponse) {
            // An item that is past its deadline stands under 逾期 even when it was planned for today.
            late = today.overdue + today.items.filter { item in !item.isDone && (item.dueDate.map { $0 < today.date } ?? false) }
            let ids = Set(late.map(\.id)), rest = today.items.filter { !ids.contains($0.id) }
            daytime = rest.filter { !$0.evening }
            evening = rest.filter(\.evening)
        }
    }

    var body: some View {
        let groups = loader.value.map(Groups.init)
        ListPage(failed: loader.failed, items: groups.map { $0.late + $0.daytime + $0.evening } ?? [], retry: load) {
            let day = loader.value?.date ?? model.today
            PageTitle(text: L("nav.today"), detail: "\(L("date.md", day.month, day.day)) \(Format.weekdayLong(day))") {
                Image(systemName: "star.fill").font(.app(19)).foregroundStyle(Palette.star)
            } trailing: { EmptyView() }
            if let today = loader.value, let groups {
                if today.habits.isEmpty && today.items.isEmpty && today.overdue.isEmpty && today.events.isEmpty && nav.draft == nil {
                    Blank(title: L("today.empty"), text: M("today.emptyTip"))
                } else {
                    content(today, groups)
                }
            } else if !loader.failed {
                Waiting()
            }
        }
        .task(id: model.dataVersion) { await load() }
        .task {
            // The free time is counted from now, so the sentence goes stale by itself.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { await load() }
            }
        }
    }

    private func load() async { await loader.load(model) { try await $0.today() } }

    @ViewBuilder private func content(_ today: TodayResponse, _ groups: Groups) -> some View {
        BudgetLine(budget: TodayBudget(today, workEnd: model.user?.workEnd ?? "")).padding(.bottom, 10)
        // What is over gives way first when not everything fits.
        let events = today.events.count <= 5 ? today.events : today.events.filter { ($0.end ?? .distantFuture) > model.serverNow }
        ForEach(events.prefix(5), id: \.entryKey) { EventLine(event: $0, on: today.date) }
        if today.events.count > min(5, events.count) {
            Button(L("list.moreEvents", today.events.count - min(5, events.count))) { nav.show(day: today.date, .day) }
                .buttonStyle(.link).font(.app(12)).padding(.leading, 56).padding(.vertical, 4)
        }
        DraftSlot()
        if !groups.late.isEmpty {
            SectionHeader(L("today.overdue"), count: String(groups.late.count), color: Palette.red)
            ItemRows(items: groups.late, options: .init(plan: false))
        }
        SectionHeader(L("today.items"), count: String(groups.daytime.filter { !model.current($0).isDone }.count))
        if groups.daytime.isEmpty { Text(L("matrix.none")).font(.app(13)).foregroundStyle(Palette.label3).padding(.leading, 34).padding(.vertical, 6) }
        ItemRows(items: groups.daytime, options: .init(plan: false))
        if !groups.evening.isEmpty {
            SectionHeader(L("when.tonight"), count: String(groups.evening.filter { !model.current($0).isDone }.count)) {
                Image(systemName: "moon.fill").font(.app(12)).foregroundStyle(Palette.indigo)
            }
            ItemRows(items: groups.evening, options: .init(plan: false))
        }
        HabitSection(records: today.habits)
    }
}

/// "18:00 前还有 3 小时空闲，4 件事项要 5 小时，排不下。…"
struct BudgetLine: View {
    let budget: TodayBudget

    var body: some View {
        budget.parts.reduce(Text("")) { text, part in
            switch part {
            case .plain(let s): return Text("\(text)\(Text(s).foregroundStyle(Palette.label2))")
            case .strong(let s): return Text("\(text)\(Text(s).foregroundStyle(Palette.label).fontWeight(.semibold))")
            case .warning(let s): return Text("\(text)\(Text(s).foregroundStyle(Palette.red).fontWeight(.semibold))")
            }
        }
        .font(.app(13)).fixedSize(horizontal: false, vertical: true)
    }
}

/// One line for a day's event: time, colour bar, title. Its popover opens beside it.
struct EventLine: View {
    @Environment(AppModel.self) private var model
    let event: Event
    /// Names the day too, where the lines are of several days.
    var showDay = false
    /// The day it is listed under. One that began before it says when it ends instead.
    var on: Day?
    @State private var open = false

    var body: some View {
        let color = Palette.project(model.project(event.projectId)?.color)
        Button { open = true } label: {
            HStack(spacing: 9) {
                Text(time).monospacedDigit().frame(minWidth: on == nil ? 40 : 56, alignment: .leading)
                if event.status == .tentative { DashedBar(color: color).frame(width: 3, height: 14) } else { RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3, height: 14) }
                Text(event.title).lineLimit(1).strikethrough(event.status == .leaving)
                if event.status == .tentative { PendingTag(text: L("cal.pending")) }
                Spacer(minLength: 0)
            }
            .font(.app(13)).foregroundStyle(Palette.label2)
            .padding(.horizontal, 8).frame(height: 23).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .leading) { EntryPopover(event: event) { open = false }.accountEnvironment(model) }
    }

    private var time: String {
        let clock = event.allDay ? L("cal.allDay") : event.start.map(model.zone.hhmm) ?? ""
        if let on, !event.allDay, let start = event.start, let end = event.end, model.zone.day(of: start) < on {
            return model.zone.day(of: end) > on ? L("cal.allDay") : L("focus.until", model.zone.hhmm(end))
        }
        guard showDay else { return clock }
        let day = event.allDay ? event.startDate : event.start.map(model.zone.day)
        return [day.map { Format.dayLabel($0, today: model.today) } ?? "", clock].joined(separator: " ")
    }
}

/// Day by day from tomorrow.
struct UpcomingPage: View {
    @Environment(AppModel.self) private var model
    @State private var loader = Loader<[UpcomingDay]>()
    @State private var extraMonths = 0

    var body: some View {
        ListPage(failed: loader.failed, items: loader.value?.flatMap(\.items) ?? [], retry: load) {
            PageTitle(text: L("nav.upcoming")) { Image(systemName: "calendar").font(.app(20)).foregroundStyle(Palette.red) } trailing: { EmptyView() }
            if let days = loader.value {
                if days.isEmpty { Blank(title: L("upcoming.empty"), text: L("upcoming.emptyTip")) }
                ForEach(days, id: \.date) { day in
                    SectionHeader(title: String(day.date.day), note: day.date == firstDay ? "\(L("day.tomorrow")) · \(Format.weekdayLong(day.date))" : Format.weekdayLong(day.date),
                                  count: day.date.month != model.today.month ? L("date.m", day.date.month) : nil) { EmptyView() } trailing: { EmptyView() }
                    ForEach(day.events, id: \.entryKey) { EventLine(event: $0, on: day.date) }
                    ItemRows(items: day.items, options: .init(plan: false))
                    HabitRows(records: day.habits)
                }
                MoreLink(title: L("upcoming.load", L("date.m", lastDay.adding(days: 1).month)), indent: 0) {
                    extraMonths += 1
                    await load()
                }
                .padding(.top, 10)
            } else if !loader.failed {
                Waiting()
            }
        }
        .task(id: model.dataVersion) { await load() }
    }

    private var firstDay: Day { model.today.adding(days: 1) }
    private var lastDay: Day { firstDay.startOfMonth.adding(months: extraMonths).endOfMonth }

    private func load() async {
        // One request per month: the server takes at most 62 days at a time.
        var ranges: [(Day, Day)] = []
        var from = firstDay
        while from <= lastDay {
            let to = min(from.endOfMonth, lastDay)
            ranges.append((from, to))
            from = to.adding(days: 1)
        }
        let chunks = ranges
        await loader.load(model) { api in
            var days: [UpcomingDay] = []
            for (from, to) in chunks { days += try await api.upcoming(from: from, to: to) }
            return days
        }
    }
}

/// Every open item, one section per project.
struct AllPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @State private var loader = Loader<[OverviewProject]>()
    @State private var limits: [String: Int] = [:]
    @State private var more: [String: [Item]] = [:]
    private static let step = 15

    var body: some View {
        ListPage(failed: loader.failed, items: loader.value?.flatMap { more[$0.projectId] ?? $0.items } ?? [], retry: load) {
            PageTitle(text: L("nav.all")) { Image(systemName: "square.stack.3d.up").font(.app(20)).foregroundStyle(Palette.teal) } trailing: { EmptyView() }
            DraftSlot()
            if let projects = loader.value {
                if projects.isEmpty { Blank(title: L("all.empty"), text: L("all.emptyTip")) }
                ForEach(projects, id: \.projectId) { entry in
                    let project = model.project(entry.projectId), items = more[entry.projectId] ?? entry.items
                    Button { nav.list = .project(entry.projectId) } label: {
                        SectionHeader(project?.name ?? "", count: String(entry.total), color: Palette.project(project?.color)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    ItemRows(items: items, options: .init(project: false, star: true))
                    if entry.total > items.count {
                        MoreLink(title: L("list.more", min(Self.step, entry.total - items.count), entry.total - items.count)) {
                            limits[entry.projectId] = items.count + Self.step
                            await expand(entry.projectId)
                        }
                    }
                }
            } else if !loader.failed {
                Waiting()
            }
        }
        .task(id: model.dataVersion) { await load() }
    }

    private func load() async {
        await loader.load(model) { try await $0.overview() }
        for id in limits.keys { await expand(id) }
    }

    private func expand(_ id: String) async {
        guard let limit = limits[id] else { return }
        if let page = try? await model.api.items(.init(projectId: id), upTo: limit) { more[id] = page.items }
    }
}

/// Items not filed under a project yet.
struct InboxPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @State private var list = PagedItems()
    private let query = APIClient.ItemQuery(projectId: "none")

    var body: some View {
        ListPage(failed: list.failed, items: list.items ?? [], retry: load) {
            PageTitle(text: L("nav.inbox")) { Image(systemName: "tray").font(.app(20)).foregroundStyle(Palette.blue) } trailing: { EmptyView() }
            DraftSlot()
            if let items = list.items {
                if items.isEmpty && nav.draft == nil { Blank(title: L("inbox.empty"), text: L("inbox.emptyTip")) }
                ItemRows(items: items, options: .init(project: false))
                if list.remaining > 0 {
                    MoreLink(title: L("list.more", min(60, list.remaining), list.remaining)) { await list.more(model, query, step: 60) }
                }
            } else if !list.failed {
                Waiting()
            }
        }
        .task(id: model.dataVersion) { await load() }
    }

    private func load() async { await list.reload(model, query, first: 20) }
}

/// Finished items by month, newest first. The next batch loads on reaching the end.
struct DonePage: View {
    @Environment(AppModel.self) private var model
    @State private var list = PagedItems()
    private let query = APIClient.ItemQuery(status: "done")

    var body: some View {
        ListPage(failed: list.failed, items: list.items ?? [], retry: load) {
            PageTitle(text: L("nav.done"), detail: list.items.map { _ in L("done.total", list.total) }) {
                Image(systemName: "checkmark.square").font(.app(20)).foregroundStyle(Palette.green)
            } trailing: { EmptyView() }
            if let items = list.items {
                if items.isEmpty {
                    Blank(title: L("done.empty"), text: L("done.emptyTip"))
                } else {
                    ForEach(months(items), id: \.title) { month in
                        SectionHeader(month.title)
                        ItemRows(items: month.items)
                    }
                    if list.remaining > 0 {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(16).task(id: items.count) { await list.more(model, query, step: 50) }
                    } else {
                        Text(L("done.end")).font(.app(12)).foregroundStyle(Palette.label3).frame(maxWidth: .infinity).padding(18)
                    }
                }
            } else if !list.failed {
                Waiting()
            }
        }
        .task(id: model.dataVersion) { await load() }
    }

    private func load() async { await list.reload(model, query, first: 50) }

    private func months(_ items: [Item]) -> [(title: String, items: [Item])] {
        var out: [(title: String, items: [Item])] = []
        for item in items {
            let day = model.zone.day(of: item.completedAt ?? item.updatedAt)
            let title = day.startOfMonth == model.today.startOfMonth ? L("done.thisMonth") : L("date.ym", day.year, day.month)
            if out.last?.title == title { out[out.count - 1].items.append(item) } else { out.append((title, [item])) }
        }
        return out
    }
}

/// What the search field finds, on the server, among open and done items.
struct SearchPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @State private var list = PagedItems()

    private var query: APIClient.ItemQuery { .init(status: "any", search: nav.search.trimmingCharacters(in: .whitespaces)) }

    var body: some View {
        ListPage(failed: list.failed, items: list.items ?? [], retry: load) {
            PageTitle(L("search.placeholder"), detail: list.items.map { _ in L("done.total", list.total) })
            if let items = list.items {
                if items.isEmpty { Blank(title: L("search.empty"), text: L("search.emptyTip")) }
                ItemRows(items: items)
                if list.remaining > 0 { MoreLink(title: L("list.more", min(50, list.remaining), list.remaining)) { await list.more(model, query, step: 50) } }
            } else if !list.failed {
                Waiting()
            }
        }
        .task(id: "\(model.dataVersion) \(nav.search)") {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { await load() }
        }
    }

    private func load() async { await list.reload(model, query, first: 50) }
}

/// A project: ring and name, notes, the summary line, the next events, then the items under headings.
struct ProjectPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let id: String

    private struct Content: Sendable {
        let detail: ProjectDetail
        let items: [Item]
    }

    @State private var loader = Loader<Content>()
    @State private var done = PagedItems()
    @State private var showDone = false
    @State private var folded: Set<String> = []
    @State private var deleting: Project?
    @State private var deletingHeading: Heading?

    private var doneQuery: APIClient.ItemQuery { .init(status: "done", projectId: id) }

    var body: some View {
        let content = loader.value
        let headings = (content?.detail.headings ?? []).sorted { $0.position < $1.position }
        let known = Set(headings.map(\.id))
        let loose = (content?.items ?? []).filter { !($0.headingId.map(known.contains) ?? false) }
        let filed = headings.map { heading in (heading, (content?.items ?? []).filter { $0.headingId == heading.id }) }
        let order = loose + filed.filter { !folded.contains($0.0.id) }.flatMap(\.1) + (showDone ? done.items ?? [] : [])
        ListPage(failed: loader.failed, items: order, retry: load) {
            if let content {
                top(content.detail)
                DraftSlot()
                if content.items.isEmpty && headings.isEmpty && nav.draft == nil {
                    Blank(title: L("project.empty"), text: M("project.emptyTip"), top: 60).padding(.bottom, 24)
                }
                ItemRows(items: loose, options: .init(project: false, star: true))
                ForEach(filed, id: \.0.id) { heading, items in section(heading, items) }
                HabitSection(records: content.detail.habits, showProject: false)
                finished(content.detail.project)
            } else if !loader.failed {
                Waiting()
            }
        }
        .task(id: model.dataVersion) { await load() }
        .modifier(DeleteProject(project: $deleting))
        .deleteAlert({ (heading: Heading) in M("heading.deleteAsk", heading.name) }, text: M("heading.deleteText"), item: $deletingHeading) { heading in
            _ = await model.write { try await $0.deleteHeading(heading.id) }
        }
    }

    private func load() async {
        let id = id
        await loader.load(model) { api in
            async let detail = api.project(id)
            async let items = api.items(.init(projectId: id), upTo: .max)
            return Content(detail: try await detail, items: try await items.items)
        }
        if showDone { await done.reload(model, doneQuery, first: 10) }
    }

    @ViewBuilder private func top(_ detail: ProjectDetail) -> some View {
        let project = detail.project, total = project.openCount + project.doneCount
        PageTitle(text: project.name) {
            ProgressRing(color: Palette.project(project.color), fraction: total > 0 ? Double(project.doneCount) / Double(total) : 0, size: 22)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
        } trailing: {
            Menu { ProjectMenu(project: project, nav: nav, deleting: $deleting) } label: { Image(systemName: "ellipsis.circle").font(.app(16)).foregroundStyle(Palette.label2) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("project.menu"))
        }
        if !project.notes.isEmpty { Text(project.notes).font(.app(13)).foregroundStyle(Palette.label2).textSelection(.enabled).padding(.bottom, 8) }
        if let summary = ProjectSummary.text(open: project.openCount, unplanned: detail.unplannedCount, focusWeekMinutes: detail.focusWeekMinutes) {
            Text(summary).font(.app(13)).foregroundStyle(Palette.label2).padding(.bottom, 6)
        }
        ForEach(detail.upcomingEvents.prefix(3), id: \.entryKey) { EventLine(event: $0, showDay: true) }
        Color.clear.frame(height: 8)
    }

    @ViewBuilder private func section(_ heading: Heading, _ items: [Item]) -> some View {
        let shut = folded.contains(heading.id)
        SectionHeader(title: heading.name, count: items.isEmpty ? nil : String(items.filter { !model.current($0).isDone }.count)) {
            Button { withAnimation(.snappy) { if shut { folded.remove(heading.id) } else { folded.insert(heading.id) } } } label: {
                Image(systemName: "chevron.right").font(.app(10, .bold)).foregroundStyle(Palette.label2).rotationEffect(.degrees(shut ? 0 : 90)).frame(width: 14, height: 14)
            }
            .buttonStyle(.plain).accessibilityLabel(heading.name).accessibilityValue(shut ? M("fold.shut") : M("fold.open"))
        } trailing: {
            Menu {
                Button(M("heading.addItem")) {
                    folded.remove(heading.id)
                    nav.startDraft(NewItemContext(projectId: id, headingId: heading.id))
                }
                Button(M("heading.rename")) { nav.sheet = .name(.renameHeading(heading)) }
                Divider()
                Button(M("heading.delete"), role: .destructive) { deletingHeading = heading }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Palette.label2) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("common.more"))
        }
        if !shut {
            DraftSlot(heading: heading.id)
            ItemRows(items: items, options: .init(project: false, star: true))
        }
    }

    @ViewBuilder private func finished(_ project: Project) -> some View {
        if project.doneCount > 0 {
            if showDone, let items = done.items {
                SectionHeader(L("nav.done"), count: String(done.total))
                ItemRows(items: items, options: .init(project: false))
                if done.remaining > 0 { MoreLink(title: L("list.more", min(30, done.remaining), done.remaining)) { await done.more(model, doneQuery, step: 30) } }
            } else {
                MoreLink(title: L("project.showDone", project.doneCount), indent: 8) {
                    await done.reload(model, doneQuery, first: 10)
                    showDone = true
                }
                .padding(.top, 14)
            }
        }
    }
}
