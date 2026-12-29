import SwiftUI

/// The time left as the menu bar shows it, renewed every second only while a timer runs.
@MainActor
@Observable
final class MenuBarClock {
    private(set) var text: String?
    private(set) var state: Focus.State = .idle
    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private var ticking: Task<Void, Never>?

    init(model: AppModel) { self.model = model }

    func update(_ focus: Focus?) {
        ticking?.cancel()
        state = focus?.state ?? .idle
        guard let session = focus?.session, state == .work || state == .rest else {
            text = state == .over ? L("focus.timeUp") : nil
            return
        }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.text = FocusMath.mmss(FocusMath.secondsLeft(end: session.end, now: self.model.serverNow))
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

struct MenuBarLabel: View {
    let clock: MenuBarClock

    var body: some View {
        HStack(spacing: 4) {
            switch clock.state {
            case .idle: Image(nsImage: Self.mark)
            case .work: Image(systemName: "timer")
            case .over: Image(systemName: "bell.fill")
            case .rest: Image(systemName: "cup.and.saucer.fill")
            }
            if let text = clock.text { Text(text).monospacedDigit() }
        }
        .accessibilityLabel(clock.text.map { "Keduly \($0)" } ?? "Keduly")
    }

    /// The K of the icon, drawn in the menu bar's own colour.
    private static let mark: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let path = NSBezierPath()
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: NSPoint(x: 5, y: 4)); path.line(to: NSPoint(x: 5, y: 14))
            path.move(to: NSPoint(x: 13, y: 4)); path.line(to: NSPoint(x: 6.8, y: 9)); path.line(to: NSPoint(x: 13, y: 14))
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// The panel under the menu bar item: the timer, the next event, what is left today.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @State private var today = Loader<TodayResponse>()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.phase == .signedIn {
                timer.padding(14)
                Divider()
                agenda.padding(.horizontal, 14).padding(.vertical, 10)
                Divider()
            } else {
                Text(M("menu.signedOut")).foregroundStyle(Palette.label2).padding(14)
                Divider()
            }
            HStack(spacing: 14) {
                Button(M("menu.open")) {
                    dismiss()
                    if Services.shared.openMainWindow == nil { Services.shared.openMainWindow = { openWindow(id: "main") } }
                    Services.shared.showMainWindow()
                }
                if model.phase == .signedIn { Button(L("item.new")) { dismiss(); Services.shared.quickEntry.show() } }
                Spacer()
                Button { dismiss(); NSApp.activate(); openSettings() } label: { Image(systemName: "gearshape") }.help(L("settings.title")).accessibilityLabel(L("settings.title"))
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help(M("menu.quit")).accessibilityLabel(M("menu.quit"))
            }
            .buttonStyle(.plain).font(.app(12)).foregroundStyle(Palette.label2)
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(width: 300)
        .task(id: model.dataVersion) { if model.phase == .signedIn { await today.load(model) { try await $0.today() } } }
        // The panel outlives the session, which must not leave its day to the next one.
        .onChange(of: model.user?.id) { today = Loader() }
        // Opening it is a wish to see how things stand now.
        .onAppear { if model.phase == .signedIn { Task { await model.poll() } } }
    }

    @ViewBuilder private var timer: some View {
        if let focus = model.focus, focus.state != .idle, let session = focus.session {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    if focus.state == .over { TomatoMark(size: 30) } else {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            HStack(spacing: 10) {
                                MiniRing(color: Color(nsColor: model.focusColor(focus.state, projectId: session.projectId)),
                                         fraction: FocusMath.fractionLeft(end: session.end, plannedMinutes: session.plannedMinutes, now: model.serverNow), size: 28)
                                Text(FocusMath.mmss(FocusMath.secondsLeft(end: session.end, now: model.serverNow))).font(.app(24, .light)).monospacedDigit()
                            }
                        }
                    }
                    Text(focus.state == .rest ? L("focus.resting") : session.title.isEmpty ? L("focus.free") : session.title).font(.app(13)).lineLimit(2)
                }
                FlowLayout(spacing: 6) { FocusActions(focus: focus, session: session, canFinish: session.itemId != nil, compact: true) }.controlSize(.small)
            }
        } else {
            let next = FocusPicker.candidates(today.value).first
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(next?.title ?? L("focus.free")).font(.app(13, .medium)).lineLimit(1)
                    Text(L("focus.nth", (model.focus?.tomatoesToday ?? 0) + 1)).font(.app(11.5)).foregroundStyle(Palette.label2)
                }
                Spacer()
                AsyncButton(L("focus.start")) { let id = next?.id; await model.focusAction { try await $0.startFocus(itemId: id) } }.buttonStyle(.borderedProminent).controlSize(.small)
            }
        }
    }

    @ViewBuilder private var agenda: some View {
        let now = model.serverNow
        let open = FocusPicker.candidates(today.value).map(model.current)
        VStack(alignment: .leading, spacing: 7) {
            if let event = today.value?.events.first(where: { !$0.allDay && ($0.end ?? .distantPast) > now && $0.status == .confirmed }), let start = event.start {
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Palette.project(model.project(event.projectId)?.color)).frame(width: 3, height: 14)
                    Text(event.title).lineLimit(1)
                    Spacer()
                    Text(start <= now ? M("menu.now") : model.zone.hhmm(start)).monospacedDigit().foregroundStyle(Palette.label2)
                }
            }
            if today.value != nil && open.isEmpty { Text(M("menu.allDone")).foregroundStyle(Palette.label2) }
            ForEach(open.prefix(6)) { item in
                HStack(spacing: 8) {
                    Checkbox(on: item.isDone, color: model.color(item), size: 14, label: L("item.complete", item.title)) { await model.toggle(item) }
                    if item.important { Text("!").fontWeight(.heavy).foregroundStyle(Palette.orange) }
                    Text(item.title).lineLimit(1).strikethrough(item.isDone).foregroundStyle(item.isDone ? Palette.label2 : Palette.label)
                    Spacer(minLength: 0)
                }
            }
            if open.count > 6 { Text(M("menu.more", open.count - 6)).font(.app(11.5)).foregroundStyle(Palette.label2) }
        }
        .font(.app(13))
    }
}
