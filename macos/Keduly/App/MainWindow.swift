import SwiftUI

/// One window: the sign-in form, the app, or the wait in between.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var nav = Navigator()
    @SceneStorage("place") private var place = ""

    var body: some View {
        Group {
            switch model.phase {
            case .launching(let failed):
                Group {
                    if failed {
                        VStack(spacing: 12) {
                            Text(L("error.network")).foregroundStyle(Palette.label2)
                            HStack {
                                AsyncButton(L("account.signOut")) { await model.signOut() }
                                AsyncButton(L("common.retry")) { await model.enter() }.keyboardShortcut(.defaultAction)
                            }
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .signedOut:
                SignInView()
            case .signedIn:
                SignedIn(nav: nav)
            }
        }
        .frame(minWidth: 860, minHeight: 540)
        .environment(nav)
        .focusedSceneValue(\.navigator, nav)
        .onAppear {
            nav.place = place
            Services.shared.openMainWindow = { openWindow(id: "main") }
        }
        .onChange(of: nav.place) { _, new in place = new }
        .onChange(of: model.phase) { _, phase in if phase == .signedOut { nav.reset() } }
    }
}

extension FocusedValues {
    @Entry var navigator: Navigator?
}

private struct SignedIn: View {
    @Environment(AppModel.self) private var model
    @Bindable var nav: Navigator
    @AppStorage(Prefs.askedZone) private var askedZone = ""
    @State private var asksZone = false

    /// The running timer takes the whole window.
    private var zen: (Focus, FocusSession)? {
        guard nav.mode == .focus, nav.focusPage == .timer, !nav.timerCollapsed, nav.search.isEmpty,
              let focus = model.focus, focus.state != .idle, let session = focus.session else { return nil }
        return (focus, session)
    }

    var body: some View {
        ZStack {
            if let (focus, session) = zen {
                TimerPage(focus: focus, session: session).transition(.opacity)
            } else {
                split.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: zen == nil)
        .overlay(alignment: .bottom) { HUD().animation(.snappy, value: model.notice ?? nav.hud) }
        .sheet(item: $nav.sheet) { sheet in
            switch sheet {
            case .newProject(let area): ProjectEditor(project: nil, area: area)
            case .editProject(let project): ProjectEditor(project: project)
            case .newEvent(let day): EventEditor(event: nil, day: day).frame(width: 360)
            case .habit(let habit): HabitEditor(habit: habit)
            case .name(let request): NameEditor(request: request)
            }
        }
        .deleteAlert({ (items: [Item]) in items.count == 1 ? L("item.deleteAsk") : M("item.deleteMany", items.count) }, text: M("delete.undoable"), item: $nav.deleting) { items in
            nav.closeCard()
            nav.clearSelection()
            await model.delete(items)
        }
        .alert(M("zone.title"), isPresented: $asksZone) {
            Button(M("zone.switch", TimeZone.current.identifier)) {
                Task { _ = await model.write { try await $0.updateMe(UserPatch(timezone: TimeZone.current.identifier)) } }
            }
            Button(M("zone.keep", model.user?.timezone ?? ""), role: .cancel) {}
        } message: {
            Text(M("zone.text", TimeZone.current.identifier, model.user?.timezone ?? ""))
        }
        .task(id: model.user?.timezone) { await checkZone() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in Task { await checkZone() } }
    }

    /// Follows the Mac's zone when the account says so, otherwise asks once per zone.
    private func checkZone() async {
        let here = TimeZone.current.identifier
        guard let user = model.user, user.timezone != here else { return }
        if user.timezoneAuto {
            _ = await model.write { try await $0.updateMe(UserPatch(timezone: here)) }
        } else if askedZone != here {
            askedZone = here
            asksZone = true
        }
    }

    private var split: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 320)
        } detail: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.background)
                .navigationTitle(title)
                .toolbar(removing: .title)
                .toolbar { MainToolbar(nav: nav) }
        }
        .searchable(text: $nav.search, isPresented: $nav.searching, placement: .toolbar, prompt: L("search.placeholder"))
    }

    @ViewBuilder private var content: some View {
        if !nav.search.trimmingCharacters(in: .whitespaces).isEmpty {
            SearchPage()
        } else {
            switch nav.mode {
            case .items:
                switch nav.list {
                case .matrix: MatrixPage()
                case .today: TodayPage()
                case .upcoming: UpcomingPage()
                case .all: AllPage()
                case .inbox: InboxPage()
                case .habits: HabitsPage()
                case .done: DonePage()
                case .project(let id): ProjectPage(id: id).id(id)
                }
            case .calendar: CalendarPage()
            case .focus:
                switch nav.focusPage {
                case .timer: FocusIdlePage()
                case .stats: StatsPage()
                }
            }
        }
    }

    /// The window's name in the 窗口 menu and in Mission Control.
    private var title: String {
        switch nav.mode {
        case .items: return nav.list.title(model)
        case .calendar: return L("mode.cal")
        case .focus: return L("mode.focus")
        }
    }
}

extension ListRoute {
    @MainActor func title(_ model: AppModel) -> String {
        switch self {
        case .project(let id): return model.project(id)?.name ?? ""
        case .habits: return L("habit.heading")
        default: return L("nav." + rawValue)
        }
    }

    var symbol: String {
        switch self {
        case .matrix: return "square.grid.2x2"
        case .today: return "star.fill"
        case .upcoming: return "calendar"
        case .all: return "square.stack.3d.up"
        case .inbox: return "tray"
        case .habits: return "repeat"
        case .done: return "checkmark.square"
        case .project: return "circle"
        }
    }

    var color: Color {
        switch self {
        case .matrix: return Palette.orange
        case .today: return Palette.star
        case .upcoming: return Palette.red
        case .all: return Palette.teal
        case .inbox: return Palette.blue
        case .habits: return Palette.purple
        case .done: return Palette.green
        case .project: return Palette.tint
        }
    }
}

struct MainToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model
    @Bindable var nav: Navigator

    var body: some ToolbarContent {
        // Without a title nothing else keeps the buttons on the right.
        ToolbarSpacer(.flexible, placement: .primaryAction)
        if nav.mode == .calendar && nav.search.isEmpty {
            ToolbarItem(placement: .principal) {
                Picker(L("view.label"), selection: $nav.span) {
                    ForEach(CalendarSpan.allCases, id: \.self) { Text(M("view." + $0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button(M("cal.back"), systemImage: "chevron.left") { step(-1) }
                Button { nav.day = nil } label: { Text(L("day.today")).foregroundStyle(Palette.red).fontWeight(.medium) }
                Button(M("cal.forward"), systemImage: "chevron.right") { step(1) }
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        if let focus = model.focus, focus.state != .idle, let session = focus.session {
            ToolbarItem(placement: .primaryAction) { FocusCapsule(focus: focus, session: session) }
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            Button(nav.addTitle, systemImage: "plus") { nav.addHere(today: model.today) }
                .help(nav.addTitle)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { nav.showsActivity.toggle() } label: { Image(systemName: "bell") }
                .badge(model.counts.pending)
                .help(L("activity.title"))
                .accessibilityLabel(model.counts.pending > 0 ? L("activity.titleWaiting", model.counts.pending) : L("activity.title"))
                .popover(isPresented: $nav.showsActivity, arrowEdge: .bottom) { ActivityPanel().accountEnvironment(model) }
        }
    }

    private func step(_ by: Int) { nav.day = nav.span.step(nav.day ?? model.today, by) }
}

extension Navigator {
    var addTitle: String {
        switch mode {
        case .calendar: return L("event.new")
        case .items where list == .habits: return L("habit.new")
        default: return L("item.new")
        }
    }
}

/// The running timer, away from its page: a draining ring, the time left and what it is on.
struct FocusCapsule: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let focus: Focus
    let session: FocusSession

    var body: some View {
        Button { nav.showTimer() } label: {
            HStack(spacing: 6) {
                if focus.state == .over {
                    TomatoMark(size: 15)
                    Text(L("focus.timeUp")).fontWeight(.semibold)
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        HStack(spacing: 6) {
                            MiniRing(color: Color(nsColor: model.focusColor(focus.state, projectId: session.projectId)),
                                     fraction: FocusMath.fractionLeft(end: session.end, plannedMinutes: session.plannedMinutes, now: model.serverNow), size: 15)
                            Text(FocusMath.mmss(FocusMath.secondsLeft(end: session.end, now: model.serverNow))).monospacedDigit().fontWeight(.semibold)
                        }
                    }
                }
                Text(focus.state == .rest ? L("focus.resting") : session.title.isEmpty ? L("focus.free") : session.title)
                    .foregroundStyle(Palette.label2).lineLimit(1).frame(maxWidth: 140)
            }
            .font(.app(12))
            .padding(.horizontal, 4)
        }
        .help(L("focus.back"))
    }
}
