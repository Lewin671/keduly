import SwiftUI

/// The sidebar navigates within the current mode.
struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        Group {
            switch nav.mode {
            case .items: ItemsSidebar()
            case .calendar: CalendarSidebar()
            case .focus: FocusSidebar()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker(M("mode.label"), selection: $nav.mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.unreachable {
                ErrorLine { await model.poll(); model.reloadAll() }.padding(.horizontal, 14).padding(.bottom, 6)
            }
        }
    }
}

private struct ItemsSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @State private var deletingArea: Area?
    @State private var deletingProject: Project?
    @AppStorage("foldedAreas") private var folded = ""

    var body: some View {
        List(selection: Binding(get: { nav.search.isEmpty ? nav.list : nil }, set: { if let list = $0 { nav.show(list) } })) {
            Section {
                ForEach(ListRoute.smart, id: \.self) { list in
                    Label { Text(list.title(model)) } icon: { Image(systemName: list.symbol).foregroundStyle(list.color) }
                        .badge(badge(list))
                        .tag(list)
                        .modifier(DropOnList(list: list))
                }
            }
            ForEach(Array(model.projectGroups.enumerated()), id: \.offset) { _, group in
                if let area = group.area {
                    Section(isExpanded: expanded(area.id)) {
                        ForEach(group.projects) { row($0) }
                    } header: {
                        Text(area.name).contextMenu {
                            Button(L("project.new")) { nav.sheet = .newProject(area: area.id) }
                            Button(M("area.rename")) { nav.sheet = .name(.renameArea(area)) }
                            Divider()
                            Button(M("area.delete"), role: .destructive) { deletingArea = area }
                        }
                    }
                } else {
                    Section { ForEach(group.projects) { row($0) } }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button(L("project.new"), systemImage: "plus") { nav.sheet = .newProject(area: nil) }
                    .buttonStyle(.plain).font(.app(12)).foregroundStyle(Palette.label2)
                    .contextMenu { Button(M("area.new")) { nav.sheet = .name(.newArea) } }
                Spacer()
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .deleteAlert({ (area: Area) in M("area.deleteAsk", area.name) }, text: M("area.deleteText"), item: $deletingArea) { area in
            _ = await model.write { try await $0.deleteArea(area.id) }
        }
        .modifier(DeleteProject(project: $deletingProject))
    }

    private func badge(_ list: ListRoute) -> Text? {
        let count = list == .inbox ? model.counts.inbox : list == .today ? model.counts.today : 0
        return count > 0 ? Text(Format.cap(count)) : nil
    }

    private func row(_ project: Project) -> some View {
        let total = project.openCount + project.doneCount
        return Label {
            Text(project.name).lineLimit(1)
        } icon: {
            ProgressRing(color: Palette.project(project.color), fraction: total > 0 ? Double(project.doneCount) / Double(total) : 0, size: 14)
        }
        .tag(ListRoute.project(project.id))
        .help(project.name)
        .modifier(DropOnList(list: .project(project.id)))
        .contextMenu { ProjectMenu(project: project, nav: nav, deleting: $deletingProject) }
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(get: { !folded.split(separator: ",").contains(Substring(id)) }, set: { open in
            var ids = Set(folded.split(separator: ",").map(String.init))
            if open { ids.remove(id) } else { ids.insert(id) }
            folded = ids.sorted().joined(separator: ",")
        })
    }
}

/// Editing, archiving and deleting a project: the sidebar's context menu and the menu on its page.
struct ProjectMenu: View {
    let project: Project
    let nav: Navigator
    @Binding var deleting: Project?

    var body: some View {
        Button(L("project.edit")) { nav.sheet = .editProject(project) }
        Button(M("heading.new")) { nav.sheet = .name(.newHeading(project: project.id)) }
        Divider()
        Button(M("project.archive")) {
            Task {
                let model = Services.shared.model
                guard case .success = await model.write({ try await $0.updateProject(project.id, ProjectPatch(archived: .set(true))) }) else { return }
                if nav.list == .project(project.id) { nav.list = .matrix }
                nav.hud = M("project.archived", project.name)
            }
        }
        Button(M("project.delete"), role: .destructive) { deleting = project }
    }
}

struct DeleteProject: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @Binding var project: Project?

    func body(content: Content) -> some View {
        content.deleteAlert({ (project: Project) in M("project.deleteAsk", project.name) }, text: M("project.deleteText"), item: $project) { project in
            guard case .success = await model.write({ try await $0.deleteProject(project.id) }) else { return }
            if nav.list == .project(project.id) { nav.list = .matrix }
        }
    }
}

private struct CalendarSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @AppStorage(Prefs.hiddenProjects) private var hidden = ""

    var body: some View {
        List {
            MiniMonth(selected: nav.day ?? model.today) { nav.show(day: $0, nav.span == .week ? .week : .day) }
                .padding(.bottom, 8)
                .listRowSeparator(.hidden)
            if model.projects.isEmpty {
                Text(M("side.noProjects")).font(.app(12)).foregroundStyle(Palette.label2)
            }
            ForEach(Array(model.projectGroups.enumerated()), id: \.offset) { _, group in
                if !group.projects.isEmpty {
                    Section(group.area?.name ?? M("side.projects")) {
                        ForEach(group.projects) { project in
                            Toggle(isOn: shown(project.id)) { Text(project.name).lineLimit(1) }
                                .toggleStyle(ProjectToggle(color: Palette.project(project.color)))
                                .help(project.name)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func shown(_ id: String) -> Binding<Bool> {
        Binding(get: { !HiddenProjects.ids(hidden).contains(id) }, set: { on in
            var ids = HiddenProjects.ids(hidden)
            if on { ids.remove(id) } else { ids.insert(id) }
            hidden = ids.sorted().joined(separator: ",")
        })
    }
}

/// Which projects the calendar leaves out, kept on this Mac.
enum HiddenProjects {
    static func ids(_ stored: String) -> Set<String> { Set(stored.split(separator: ",").map(String.init)) }
}

private struct ProjectToggle: ToggleStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle").font(.app(14)).foregroundStyle(color)
                configuration.label.foregroundStyle(configuration.isOn ? Palette.label : Palette.label2)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// A small month. In the year view the days carry how busy they are.
struct MiniMonth: View {
    @Environment(AppModel.self) private var model
    let selected: Day
    let pick: (Day) -> Void
    /// The month shown, when it was paged away from the selected day's.
    @State private var paged: Day?

    var body: some View {
        let month = (paged ?? selected).startOfMonth
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                Text(L("date.ym", month.year, month.month)).font(.app(13, .semibold))
                Spacer()
                page("chevron.left", M("cal.prevMonth"), -1, month)
                page("chevron.right", M("cal.nextMonth"), 1, month)
            }
            MonthDays(month: month, heat: nil, selected: selected, pick: pick)
        }
        .onChange(of: selected) { paged = nil }
    }

    private func page(_ symbol: String, _ label: String, _ by: Int, _ month: Day) -> some View {
        Button { paged = month.adding(months: by) } label: {
            Image(systemName: symbol).font(.app(11, .semibold)).foregroundStyle(Palette.label2).frame(width: 22, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// The days of one month, Monday first.
struct MonthDays: View {
    @Environment(AppModel.self) private var model
    let month: Day
    /// Entries per day, for the year view; nil draws none and shows the neighbouring months' days.
    let heat: [Day: Int]?
    var selected: Day?
    let pick: (Day) -> Void

    var body: some View {
        let first = month.startOfWeek
        Grid(horizontalSpacing: 0, verticalSpacing: 2) {
            GridRow {
                ForEach(Format.weekdayLetters, id: \.self) { Text($0).font(.app(10)).foregroundStyle(Palette.label3).frame(maxWidth: .infinity) }
            }
            ForEach(0..<6, id: \.self) { week in
                GridRow {
                    ForEach(0..<7, id: \.self) { cell(first.adding(days: week * 7 + $0)) }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ day: Day) -> some View {
        let inMonth = day.month == month.month
        if !inMonth && heat != nil {
            Color.clear.frame(maxWidth: .infinity, minHeight: 23)
        } else {
            let today = day == model.today, chosen = day == selected
            Button { pick(day) } label: {
                Text(String(day.day)).font(.app(11.5, today || chosen ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(today ? .white : inMonth ? Palette.label : Palette.label3)
                    .frame(width: 23, height: 23)
                    .background(today ? Palette.red : chosen ? Palette.fill2 : heat.map { Palette.orange.opacity(min(0.55, Double($0[day] ?? 0) * 0.09)) } ?? .clear, in: Circle())
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("date.md", day.month, day.day))
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }
}

private struct FocusSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @State private var today = Loader<TodayResponse>()

    private enum Row: Hashable {
        case page(FocusPage)
        case item(String)
        case free
    }

    var body: some View {
        let items = FocusPicker.candidates(today.value)
        List(selection: Binding(get: { nav.search.isEmpty ? .page(nav.focusPage) : nil }, set: { (row: Row?) in
            nav.search = ""
            switch row {
            case .page(.timer): nav.showTimer()
            case .page(.stats): nav.focusPage = .stats
            case .item(let id): choose(.item(id))
            case .free: choose(.free)
            case nil: break
            }
        })) {
            Section {
                Label { Text(M("focus.timer")) } icon: { Image(systemName: "timer").foregroundStyle(Palette.tomato) }.tag(Row.page(.timer))
                Label { Text(L("focus.stats")) } icon: { Image(systemName: "chart.bar.fill").foregroundStyle(Palette.blue) }.tag(Row.page(.stats))
            }
            Section(M("focus.today")) {
                ForEach(items) { item in
                    choice(item.title, color: model.color(item), chosen: chosen(items) == item.id).badge(tomatoes(item)).tag(Row.item(item.id))
                        .contextMenu { ItemMenu(items: [item], target: nav) }
                }
                choice(L("focus.free"), color: Palette.label2, chosen: chosen(items) == nil).tag(Row.free)
            }
        }
        .listStyle(.sidebar)
        .task(id: model.dataVersion) { await today.load(model) { try await $0.today() } }
    }

    /// What the timer is on, or what the next tomato will be for.
    private func chosen(_ items: [Item]) -> String? {
        if let focus = model.focus, focus.state == .work || focus.state == .over { return focus.session?.itemId }
        switch nav.focusPick {
        case .free: return nil
        case .item(let id): return id
        case .automatic: return items.first?.id
        }
    }

    /// While a timer is active the choice cannot change: the click only leads back to it.
    private func choose(_ pick: FocusPick) {
        if model.focus?.state == .idle { nav.focusPick = pick }
        nav.showTimer()
    }

    private func choice(_ title: String, color: Color, chosen: Bool) -> some View {
        Label { Text(title).lineLimit(1) } icon: {
            Image(systemName: chosen ? "largecircle.fill.circle" : "circle").font(.app(11)).foregroundStyle(color)
        }
        .help(title)
    }

    private func tomatoes(_ item: Item) -> Text? {
        let need = FocusMath.tomatoesNeeded(estimateMinutes: item.estimateMinutes, tomatoMinutes: model.user?.focusMinutes ?? 25)
        guard item.focus.tomatoes > 0 || need > 0 else { return nil }
        return Text(need > 0 ? "\(item.focus.tomatoes)/\(need)" : String(item.focus.tomatoes))
    }
}
