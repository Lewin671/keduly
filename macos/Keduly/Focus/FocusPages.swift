import SwiftUI

/// The timer page when nothing covers it: the dial, what the tomato will be on, the round, the button.
struct FocusIdlePage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @State private var today = Loader<TodayResponse>()
    @State private var pickedElsewhere: Item?

    /// The item the next tomato goes to: the one picked, as long as it is still open.
    private var picked: Item? {
        let candidates = FocusPicker.candidates(today.value)
        switch nav.focusPick {
        case .free: return nil
        case .automatic: return candidates.first
        case .item(let id):
            let item = (candidates.first { $0.id == id } ?? pickedElsewhere.flatMap { $0.id == id ? $0 : nil }).map(model.current)
            return item?.isDone == false ? item : candidates.first
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if today.failed || model.unreachable { ErrorLine { await load(); await model.poll() }.padding(.horizontal, 28) }
            Spacer(minLength: 0)
            if let focus = model.focus {
                if focus.state == .idle { idle(focus) } else { running(focus) }
            } else {
                ProgressView().controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: model.dataVersion) { await load() }
    }

    private func load() async {
        await today.load(model) { try await $0.today() }
        if case .item(let id) = nav.focusPick { pickedElsewhere = try? await model.api.item(id) }
    }

    @ViewBuilder private func idle(_ focus: Focus) -> some View {
        let item = picked, minutes = model.user?.focusMinutes ?? 25
        Text(L("focus.nth", focus.tomatoesToday + 1)).font(.app(14, .semibold)).foregroundStyle(Palette.label2)
        Dial(color: Color(nsColor: model.focusColor(.idle, projectId: item?.projectId)), fraction: 1) {
            DialFigures(time: FocusMath.mmss(Double(minutes * 60)), caption: L("dur.minutes", minutes))
        }
        .padding(.top, 18)
        VStack(spacing: 3) {
            Text(item?.title ?? L("focus.free")).font(.app(18, .semibold)).lineLimit(2).multilineTextAlignment(.center)
            HStack(spacing: 5) {
                if let item {
                    if let project = model.project(item.projectId) { ColorDot(color: Palette.project(project.color)) }
                    Text(model.project(item.projectId)?.name ?? L("nav.inbox"))
                    if item.focus.tomatoes > 0 || item.estimateMinutes != nil { Text("· " + ItemText.earned(item, tomatoMinutes: minutes)) }
                } else {
                    Text(L("focus.freeNote"))
                }
            }
            .font(.app(13)).foregroundStyle(Palette.label2)
        }
        .frame(maxWidth: 420).padding(.top, 22)
        RoundMarks(focus: focus).padding(.top, 16)
        AsyncButton(L("focus.start")) { await model.startFocus(on: item, nav) }
            .buttonStyle(CapsuleButtonStyle(primary: true)).keyboardShortcut(.defaultAction).padding(.top, 24)
        Text(focus.tomatoesToday > 0 || focus.minutesToday > 0 ? L("focus.todayTotal", focus.tomatoesToday, Format.span(focus.minutesToday)) : L("stats.noStreak"))
            .font(.app(12)).foregroundStyle(Palette.label2).padding(.top, 14)
    }

    /// Put away while it runs: the same page would only repeat the toolbar's capsule.
    @ViewBuilder private func running(_ focus: Focus) -> some View {
        RoundMarks(focus: focus)
        Button(L("focus.back")) { nav.timerCollapsed = false }.buttonStyle(CapsuleButtonStyle(primary: true)).padding(.top, 20)
    }
}

/// The timer while it runs: the whole window, tinted with the project's colour. Also what a tomato
/// that ran out looks like, and the rest, in green.
struct TimerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let focus: Focus
    let session: FocusSession
    @State private var item = Loader<Item>()
    @State private var filing = false

    var body: some View {
        let colorNS = model.focusColor(focus.state, projectId: session.projectId), color = Color(nsColor: colorNS)
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Text(label).font(.app(14, .semibold)).foregroundStyle(Palette.label2)
            dial(color).padding(.top, 18)
            subject.frame(maxWidth: 460).padding(.top, 22)
            RoundMarks(focus: focus).padding(.top, 16)
            HStack(spacing: 10) { FocusActions(focus: focus, session: session, canFinish: canFinish) }.padding(.top, 26)
            Text(focus.state == .work ? L("focus.noPause") : " ").font(.app(12)).foregroundStyle(Palette.label2).padding(.top, 14)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.wash(colorNS, 0.09).ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { nav.leaveTimer() } label: { Label(L("focus.collapse"), systemImage: "chevron.down").labelStyle(.titleAndIcon) }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .task(id: "\(session.itemId ?? "") \(model.dataVersion)") {
            guard let id = session.itemId else { return }
            await item.load(model) { try await $0.item(id) }
        }
    }

    private var canFinish: Bool { session.itemId != nil && item.value?.isDone != true }

    private var label: String {
        switch focus.state {
        case .over: return L("focus.earned", focus.tomatoesToday)
        case .rest: return focus.roundDone >= focus.roundSize ? L("focus.longRest") : L("focus.rest")
        case .idle, .work: return L("focus.nth", focus.tomatoesToday + 1)
        }
    }

    @ViewBuilder private func dial(_ color: Color) -> some View {
        if focus.state == .over {
            Dial(color: color, fraction: 1) { TomatoMark(size: 92) }
        } else {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let now = model.serverNow
                Dial(color: color, fraction: FocusMath.fractionLeft(end: session.end, plannedMinutes: session.plannedMinutes, now: now)) {
                    DialFigures(time: FocusMath.mmss(FocusMath.secondsLeft(end: session.end, now: now)), caption: L("focus.until", model.zone.hhmm(session.end)))
                }
            }
        }
    }

    private var subject: some View {
        let project = model.project(session.projectId), rest = focus.state == .rest
        return VStack(spacing: 3) {
            Text(rest ? L("focus.resting") : session.title.isEmpty ? L("focus.free") : session.title).font(.app(18, .semibold)).lineLimit(2).multilineTextAlignment(.center)
            if !rest {
                HStack(spacing: 5) {
                    if let project { ColorDot(color: Palette.project(project.color)) }
                    Text(project?.name ?? L(session.itemId == nil ? "focus.freeNote" : "nav.inbox")).foregroundStyle(Palette.label2)
                    if let item = item.value, session.itemId != nil { Text("· " + ItemText.earned(item, tomatoMinutes: model.user?.focusMinutes ?? 25)).foregroundStyle(Palette.label2) }
                    if session.itemId == nil {
                        // The moment a tomato is over is when one knows what it was.
                        Button(session.title.isEmpty && session.projectId == nil ? L("focus.file") : L("focus.refile")) { filing = true }.buttonStyle(.link)
                            .popover(isPresented: $filing, arrowEdge: .bottom) { FilingPopover(session: session).accountEnvironment(model) }
                    }
                }
                .font(.app(13))
            }
        }
    }
}

/// The answers the timer takes in each state, on its page and in the menu bar.
struct FocusActions: View {
    @Environment(AppModel.self) private var model
    let focus: Focus
    let session: FocusSession
    let canFinish: Bool
    var compact = false

    var body: some View {
        switch focus.state {
        case .idle: EmptyView()
        case .work:
            button(L("focus.giveUp")) { await model.focusAction { try await $0.stopFocus() } }
            if canFinish { finish(primary: true) }
        case .over:
            if canFinish { finish(primary: false) }
            button(L("focus.again")) {
                let session = session
                await model.focusAction { try await $0.startFocus(itemId: session.itemId, title: session.title, projectId: session.projectId) }
            }
            button(focus.roundDone >= focus.roundSize ? L("focus.takeLongRest", focus.restMinutes) : L("focus.takeRest", focus.restMinutes), primary: true) {
                await model.focusAction { try await $0.restFocus() }
            }
        case .rest:
            button(L("focus.skipRest")) { await model.focusAction { try await $0.stopFocus() } }
        }
    }

    /// Ticking the item ends its timer and keeps the minutes.
    private func finish(primary: Bool) -> some View {
        button(L("focus.finish"), primary: primary) {
            guard let id = session.itemId else { return }
            _ = await model.write { try await $0.updateItem(id, ItemPatch(status: .set(.done))) }
        }
    }

    @ViewBuilder private func button(_ title: String, primary: Bool = false, action: @escaping () async -> Void) -> some View {
        if compact {
            if primary { AsyncButton(title, action: action).buttonStyle(.borderedProminent) } else { AsyncButton(title, action: action).buttonStyle(.bordered) }
        } else {
            AsyncButton(title, action: action).buttonStyle(CapsuleButtonStyle(primary: primary))
        }
    }
}

/// Saying what a session was for: a project, then one of its items, or free focus with a title.
/// Each field applies at once. The time and the tomato never change, only where they count.
struct FilingPopover: View {
    @Environment(AppModel.self) private var model
    @State var session: FocusSession
    @State private var items: [Item] = []
    @State private var title = ""
    @State private var error: String?
    @FocusState private var editing: Bool

    var body: some View {
        Form {
            Picker(L("field.project"), selection: Binding(get: { session.projectId }, set: { value in Task { await setProject(value) } })) {
                Text(L("stats.noProject")).tag(String?.none)
                ForEach(model.projects) { Text($0.name).tag(String?.some($0.id)) }
            }
            Picker(L("session.item"), selection: Binding(get: { session.itemId }, set: { value in Task { await apply(SessionPatch(itemId: Patch(value))) } })) {
                Text(L("session.noItem")).tag(String?.none)
                // The session's own item stays a choice even when it is done or belongs elsewhere.
                if let id = session.itemId, !items.contains(where: { $0.id == id }) { Text(session.title).tag(String?.some(id)) }
                ForEach(items) { Text($0.title).tag(String?.some($0.id)) }
            }
            if session.itemId == nil {
                TextField(L("session.what"), text: $title).focused($editing).onSubmit { Task { await commitTitle() } }
                    .onChange(of: editing) { _, now in if !now { Task { await commitTitle() } } }
            }
            if let error { Text(error).foregroundStyle(Palette.red) }
        }
        .padding(16).frame(width: 320)
        .onAppear { title = session.itemId == nil ? session.title : "" }
        .onDisappear { Task { await commitTitle() } }
        .task(id: session.projectId) {
            // The project's open items; without a project, today's.
            if let project = session.projectId {
                items = (try? await model.api.items(.init(projectId: project), upTo: .max))?.items ?? []
            } else {
                items = FocusPicker.candidates(try? await model.api.today())
            }
        }
    }

    /// Choosing another project takes the session off its item first: only free focus has a project of its own.
    private func setProject(_ project: String?) async {
        if session.itemId != nil { guard await apply(SessionPatch(itemId: .clear)) else { return } }
        await apply(SessionPatch(projectId: Patch(project)))
    }

    private func commitTitle() async {
        let text = title.trimmingCharacters(in: .whitespaces)
        guard session.itemId == nil, text != session.title else { return }
        await apply(SessionPatch(title: .set(text)))
    }

    @discardableResult
    private func apply(_ patch: SessionPatch) async -> Bool {
        let id = session.id
        switch await model.write(inline: true, { try await $0.updateSession(id, patch) }) {
        case .success(let updated):
            session = updated
            if updated.itemId == nil, !editing { title = updated.title }
            error = nil
            return true
        case .failure(let failure):
            error = failure.message
            return false
        }
    }
}
