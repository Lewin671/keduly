import ServiceManagement
import SwiftUI

/// The settings window. Each change is saved as it is made.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            Tab(M("settings.general"), systemImage: "gearshape") { GeneralSettings() }
            Tab(L("account.title"), systemImage: "person.crop.circle") { AccountSettings() }
            Tab(L("focusSettings.title"), systemImage: "timer") { FocusSettings() }
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Prefs.menuBar) private var menuBar = true
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle(M("settings.menuBar"), isOn: $menuBar)
                Toggle(M("settings.login"), isOn: Binding(get: { atLogin }, set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch { loginError = error.localizedDescription }
                    atLogin = SMAppService.mainApp.status == .enabled
                }))
            } footer: { if let loginError { Text(loginError).foregroundStyle(Palette.red) } }
            Section { ShortcutRow() } footer: { Text(M("settings.shortcutNote")).foregroundStyle(Palette.label2) }
            Section { LabeledContent(L("update.version"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") }
        }
        .formStyle(.grouped)
    }
}

/// The quick entry shortcut: click, then press the new keys. Delete turns it off, Esc keeps it.
private struct ShortcutRow: View {
    @State private var shortcut = Shortcut.saved
    @State private var recording = false
    @State private var taken = false
    @State private var monitor: Any?

    var body: some View {
        LabeledContent(M("quick.title")) {
            HStack {
                if taken { Text(M("shortcut.taken")).font(.app(12)).foregroundStyle(Palette.red) }
                Button(recording ? M("shortcut.press") : shortcut?.label ?? M("shortcut.off")) { if recording { stop() } else { record() } }.monospaced()
            }
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        recording = true
        taken = false
        Services.shared.quickEntry.pause(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53: break
            case 51: save(nil)
            default:
                guard let new = Shortcut(event) else { return nil }
                save(new)
            }
            stop()
            return nil
        }
    }

    private func save(_ new: Shortcut?) {
        taken = !Services.shared.quickEntry.use(new)
        shortcut = Shortcut.saved
    }

    private func stop() {
        guard recording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        Services.shared.quickEntry.pause(false)
    }
}

/// Saves one change of the account at a time: a control reads the value the server last confirmed,
/// so a second change made before the first returned would start from the old value.
@MainActor
@Observable
private final class UserSaver {
    private(set) var busy = false
    private(set) var error: String?

    func save(_ model: AppModel, _ patch: UserPatch) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        switch await model.write(inline: true, { try await $0.updateMe(patch) }) {
        case .success: error = nil
        case .failure(let failure): error = failure.message
        }
    }
}

private struct AccountSettings: View {
    @Environment(AppModel.self) private var model
    @State private var saver = UserSaver()
    @State private var name = ""
    @State private var signingOut = false
    @State private var approving = false
    @FocusState private var naming: Bool

    var body: some View {
        Form {
            if let user = model.user {
                Section {
                    TextField(L("account.name"), text: $name).focused($naming).onSubmit(saveName)
                    LabeledContent(L("account.email"), value: user.email)
                    LabeledContent(L("account.server"), value: model.server?.host() ?? "")
                } footer: { if let error = saver.error { Text(error).foregroundStyle(Palette.red) } }
                Section {
                    LabeledContent(L("account.timezone")) {
                        HStack {
                            Text(user.timezone)
                            if user.timezone != TimeZone.current.identifier {
                                AsyncButton(M("zone.switch", TimeZone.current.identifier)) { await saver.save(model, UserPatch(timezone: TimeZone.current.identifier)) }.controlSize(.small)
                            }
                        }
                    }
                    Toggle(M("zone.auto"), isOn: Binding(get: { user.timezoneAuto }, set: { on in Task { await saver.save(model, UserPatch(timezone: on ? TimeZone.current.identifier : nil, timezoneAuto: on)) } }))
                    clock(L("account.workStart"), user.workStart) { UserPatch(workStart: $0) }
                    clock(L("account.workEnd"), user.workEnd) { UserPatch(workEnd: $0) }
                } footer: { Text(L("account.hoursNote")).foregroundStyle(Palette.label2) }
                Section {
                    LabeledContent(L("approve.title")) { Button(M("approve.open")) { approving = true } }
                    LabeledContent(M("settings.web")) { Button(M("settings.webOpen")) { if let url = model.server { NSWorkspace.shared.open(url) } } }
                    Button(L("account.signOut"), role: .destructive) { signingOut = true }
                }
            } else {
                Text(M("menu.signedOut")).foregroundStyle(Palette.label2)
            }
        }
        .formStyle(.grouped)
        .disabled(saver.busy)
        // Another account's name, or one changed elsewhere, must not be saved over by what was here.
        .onChange(of: model.user, initial: true) { old, new in
            if !naming || old?.id != new?.id { name = new?.name ?? "" }
        }
        .onChange(of: naming) { _, now in if !now { saveName() } }
        .alert(L("account.signOutAsk"), isPresented: $signingOut) {
            Button(L("account.signOut"), role: .destructive) { Task { await model.signOut() } }
            Button(L("common.cancel"), role: .cancel) {}
        }
        .sheet(isPresented: $approving) { ApproveSheet().accountEnvironment(model) }
    }

    private func saveName() {
        let text = name.trimmingCharacters(in: .whitespaces)
        guard let user = model.user, text != user.name else { return }
        if text.isEmpty { name = user.name } else { Task { await saver.save(model, UserPatch(name: text)) } }
    }

    private func clock(_ title: String, _ value: String, _ patch: @escaping (String) -> UserPatch) -> some View {
        DatePicker(title, selection: Binding(get: { model.zone.date(on: model.today, minutes: Zone.minutes(ofClock: value) ?? 0) },
                                             set: { date in Task { await saver.save(model, patch(model.zone.hhmm(date))) } }), displayedComponents: .hourAndMinute)
    }
}

private struct FocusSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Prefs.focusAlerts) private var alerts = true
    @State private var saver = UserSaver()
    @State private var habits = HabitNotifications.enabled
    @State private var note = ""

    var body: some View {
        Form {
            if let user = model.user {
                Section {
                    stepper(L("focusSettings.tomato"), user.focusMinutes, 1...180, L("focusSettings.minutes")) { UserPatch(focusMinutes: $0) }
                    stepper(L("focusSettings.rest"), user.restMinutes, 1...60, L("focusSettings.minutes")) { UserPatch(restMinutes: $0) }
                    stepper(L("focusSettings.longRest"), user.longRestMinutes, 1...120, L("focusSettings.minutes")) { UserPatch(longRestMinutes: $0) }
                    stepper(L("focusSettings.round"), user.roundSize, 2...12, L("stats.unitCount")) { UserPatch(roundSize: $0) }
                } footer: { Text(saver.error ?? L("focusSettings.footer")).foregroundStyle(saver.error == nil ? Palette.label2 : Palette.red) }
            }
            Section {
                Toggle(M("settings.focusAlerts"), isOn: $alerts)
                Toggle(L("habit.reminders"), isOn: Binding(get: { habits }, set: { _ in
                    Task {
                        note = await HabitNotifications.enable()
                        habits = HabitNotifications.enabled
                        await model.syncHabitNotifications()
                    }
                }))
            } header: { Text(M("settings.notifications")) } footer: { Text(note.isEmpty ? L("habit.notificationLimit") : note).foregroundStyle(Palette.label2) }
        }
        .formStyle(.grouped)
        .onChange(of: alerts) { Services.shared.alerts.refresh() }
        .task {
            note = await HabitNotifications.reconcilePermission()
            habits = HabitNotifications.enabled
        }
    }

    private func stepper(_ title: String, _ value: Int, _ range: ClosedRange<Int>, _ unit: String, _ patch: @escaping (Int) -> UserPatch) -> some View {
        LabeledContent(title) {
            Stepper("\(value) \(unit)", value: Binding(get: { value }, set: { new in Task { await saver.save(model, patch(new)) } }), in: range).monospacedDigit()
        }
        .disabled(saver.busy)
    }
}

/// Letting another device in: the approval link it shared, then the 4 digits on its screen.
private struct ApproveSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var pin = ""
    @State private var request: PendingLogin?
    @State private var ended: Bool?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let ended {
                Text(L(ended ? "approve.done" : "approve.gone")).font(.headline)
                Text(M(ended ? "approve.doneLead" : "approve.goneLead")).foregroundStyle(Palette.label2)
                HStack { Spacer(); Button(L("common.ok")) { dismiss() }.keyboardShortcut(.defaultAction) }
            } else if let request {
                let email = model.user?.email ?? ""
                Text(L("approve.ask")).font(.headline)
                Text(request.device.isEmpty ? L("approve.leadUnknown", email) : L("approve.lead", request.device, email))
                TextField(L("approve.pin"), text: Binding(get: { pin }, set: { pin = String($0.filter(\.isNumber).prefix(4)); error = nil })).textFieldStyle(.roundedBorder).font(.system(size: 20, weight: .semibold, design: .monospaced))
                Text(L("approve.warning")).font(.app(12)).foregroundStyle(Palette.orange)
                if let error { Text(error).foregroundStyle(Palette.red) }
                HStack {
                    AsyncButton(L("approve.refuse")) { try? await model.api.refuseLoginRequest(request.id); dismiss() }
                    Spacer()
                    AsyncButton(L("approve.allow")) { await approve(request) }.keyboardShortcut(.defaultAction).disabled(pin.count != 4)
                }
            } else {
                Text(L("approve.title")).font(.headline)
                Text(M("approve.pasteLead")).foregroundStyle(Palette.label2)
                TextField(L("approve.link"), text: $link).textFieldStyle(.roundedBorder).onSubmit { Task { await read() } }
                if let error { Text(error).foregroundStyle(Palette.red) }
                HStack {
                    Spacer()
                    Button(L("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                    AsyncButton(M("continue")) { await read() }.keyboardShortcut(.defaultAction).disabled(link.isEmpty)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20).frame(width: 400)
    }

    private func read() async {
        switch ApprovalLink.parse(link, server: model.server) {
        case .notALink: error = L("approve.notLink")
        case .otherServer(let host): error = L("approve.otherServer", host)
        case .request(let id):
            do { request = try await model.api.loginRequest(id); error = nil } catch { failed(error) }
        }
    }

    private func approve(_ request: PendingLogin) async {
        do {
            try await model.api.approveLoginRequest(request.id, pin: pin)
            ended = true
        } catch let failure as APIError where failure.status == 400 {
            pin = ""
            error = L("approve.wrongPin")
        } catch { failed(error) }
    }

    /// A request that is unknown, expired, used, refused or out of pins is a 404, whichever call met it.
    private func failed(_ failure: any Error) {
        let failure = failure as? APIError
        if failure?.status == 404 { ended = false } else { error = failure?.message ?? L("error.unknown") }
    }
}
