import SwiftUI

@main
struct KedulyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(Prefs.menuBar) private var menuBar = true

    private var app: Services { .shared }

    var body: some Scene {
        WindowGroup(id: "main") {
            MainWindow()
                .accountEnvironment(app.model)
        }
        .defaultSize(width: 1080, height: 740)
        .windowToolbarStyle(.unified)
        .commands { AppCommands(model: app.model, undo: app.undo) }

        Settings {
            SettingsView()
                .accountEnvironment(app.model)
        }

        MenuBarExtra(isInserted: $menuBar) {
            // One per account: the panel outlives a session and must not carry its day to the next.
            MenuBarPanel()
                .id(app.model.user?.id)
                .accountEnvironment(app.model)
        } label: {
            MenuBarLabel(clock: app.clock)
        }
        .menuBarExtraStyle(.window)
    }
}

enum Prefs {
    static let menuBar = "menuBarItem"
    static let quickEntry = "quickEntryShortcut"
    static let focusAlerts = "focusAlerts"
    static let hiddenProjects = "hiddenProjects"
    static let askedZone = "askedZone"
}

/// What the app has one of, whatever windows are open.
@MainActor
final class Services {
    static let shared = Services()

    let model: AppModel
    let undo = UndoLog()
    let clock: MenuBarClock
    let alerts: FocusAlerts
    let quickEntry: QuickEntry
    /// Opens a main window; set by the first scene that can.
    var openMainWindow: (() -> Void)?

    private init() {
        var store: any SessionStore = KeychainSessionStore()
        #if DEBUG
        // Neither the tests nor a run with an account of its own may touch the kept session.
        let env = ProcessInfo.processInfo.environment
        if env["KEDULY_SERVER"] != nil || env["XCTestConfigurationFilePath"] != nil { store = MemorySessionStore() }
        #endif
        model = AppModel(api: APIClient(store: store))
        clock = MenuBarClock(model: model)
        alerts = FocusAlerts(model: model)
        quickEntry = QuickEntry(model: model)
        model.pollsInBackground = true
        model.onSessionEnd = { [undo] in undo.forget() }
        model.onFocus = { [clock, alerts] focus in
            clock.update(focus)
            alerts.update(focus)
        }
    }

    /// Brings a main window to the front, opening one when none is left.
    func showMainWindow() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true && ($0.isVisible || $0.isMiniaturized) }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow?()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var app: Services { .shared }

    /// Unit tests run inside the app and must not touch the session, the server or the system.
    private var testing: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !testing else { return }
        NSWindow.allowsAutomaticWindowTabbing = false
        app.alerts.install()
        app.quickEntry.install()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                let model = Services.shared.model
                guard model.phase == .signedIn else { return }
                // The network takes a moment to come back.
                try? await Task.sleep(for: .seconds(2))
                await model.poll()
            }
        }
        Task {
            #if DEBUG
            if await DebugLaunch.run(app.model) { return }
            #endif
            await app.model.start()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { if !testing { app.model.setActive(true) } }
    func applicationDidResignActive(_ notification: Notification) { if !testing { app.model.setActive(false) } }

    /// With the menu bar item turned off there would be no way back to an app without windows but the Dock, which is enough.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { app.showMainWindow() }
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let item = NSMenuItem(title: M("quick.title"), action: #selector(quickEntry), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func quickEntry() { app.quickEntry.show() }
}

#if DEBUG
/// Development only: sign in with KEDULY_SERVER, KEDULY_EMAIL and KEDULY_PASSWORD, kept in memory, not in the Keychain.
@MainActor
enum DebugLaunch {
    static func run(_ model: AppModel) async -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard let server = env["KEDULY_SERVER"].flatMap({ try? ServerAddress.parse($0) }),
              let email = env["KEDULY_EMAIL"], let password = env["KEDULY_PASSWORD"] else { return false }
        await model.api.setUnauthenticatedHandler { [weak model] in await model?.sessionEnded() }
        do { try await model.signIn(server: server, email: email, password: password, registerAs: nil) } catch { model.sessionEnded() }
        return true
    }
}

/// A session for one run.
final class MemorySessionStore: SessionStore, @unchecked Sendable {
    private var kept: SessionCredentials?
    func load() -> SessionCredentials? { kept }
    func save(_ credentials: SessionCredentials) { kept = credentials }
    func clear() { kept = nil }
}
#endif
