import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A panel over whatever app is in front, for one new item.
@MainActor
final class QuickEntry {
    private let model: AppModel
    private var panel: Panel?
    private let hotKey = HotKey()

    init(model: AppModel) { self.model = model }

    func install() {
        hotKey.action = { [weak self] in self?.toggle() }
        hotKey.set(Shortcut.saved)
    }

    /// Changes the global shortcut; nil turns it off. False when another app has it.
    func use(_ shortcut: Shortcut?) -> Bool {
        guard hotKey.set(shortcut) else {
            hotKey.set(Shortcut.saved)
            return false
        }
        Shortcut.saved = shortcut
        return true
    }

    /// While a new shortcut is being typed the old one must not fire.
    func pause(_ paused: Bool) { hotKey.set(paused ? nil : Shortcut.saved) }

    func toggle() { if panel?.isVisible == true { close() } else { show() } }

    func show() {
        guard model.phase == .signedIn else { return Services.shared.showMainWindow() }
        let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 150), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        let form = NewItemForm(context: NewItemContext(), style: .panel, close: { [weak self] in self?.close() })
            .frame(width: 560)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accountEnvironment(model)
        let host = NSHostingController(rootView: form)
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame { panel.setFrameTopLeftPoint(NSPoint(x: area.midX - 280, y: area.maxY - area.height * 0.24)) }
        self.panel?.orderOut(nil)
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        // The content is laid out before the panel has the keyboard, so the title has to be given it.
        host.view.layoutSubtreeIfNeeded()
        DispatchQueue.main.async {
            if !(panel.firstResponder is NSText), let title = Self.field(in: host.view) { panel.makeFirstResponder(title) }
        }
    }

    /// The first text field, which is the title.
    private static func field(in view: NSView) -> NSView? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for child in view.subviews { if let found = field(in: child) { return found } }
        return nil
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// A borderless window refuses the keyboard unless told otherwise.
    final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }
}

/// A key with modifiers, as `⌃⌥N`.
struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32
    var label: String

    static let standard = Shortcut(key: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥N")

    /// nil when it was turned off.
    static var saved: Shortcut? {
        get {
            guard let data = UserDefaults.standard.data(forKey: Prefs.quickEntry) else { return standard }
            return try? JSONDecoder().decode(Shortcut?.self, from: data)
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Prefs.quickEntry) }
    }

    /// nil unless the event has a modifier that keeps it apart from typing.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) else { return nil }
        var carbon = 0, text = ""
        for (flag, bit, symbol) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")] where flags.contains(flag) {
            carbon |= bit
            text += symbol
        }
        let names: [Int: String] = [kVK_Space: M("key.space"), kVK_Return: "↩", kVK_Tab: "⇥", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        guard let name = names[Int(event.keyCode)] ?? event.charactersIgnoringModifiers?.uppercased(), !name.isEmpty else { return nil }
        self.init(key: UInt32(event.keyCode), modifiers: UInt32(carbon), label: text + name)
    }

    init(key: UInt32, modifiers: UInt32, label: String) {
        self.key = key
        self.modifiers = modifiers
        self.label = label
    }
}

/// One system-wide shortcut. Carbon's is the only one that needs no permission to watch the keyboard.
@MainActor
private final class HotKey {
    var action: () -> Void = {}
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?

    @discardableResult
    func set(_ shortcut: Shortcut?) -> Bool {
        if let registered { UnregisterEventHotKey(registered) }
        registered = nil
        guard let shortcut else { return true }
        listen()
        let id = EventHotKeyID(signature: OSType(0x4B44_4C59), id: 1)
        return RegisterEventHotKey(shortcut.key, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &registered) == noErr
    }

    private func listen() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            // Carbon calls on the main thread.
            MainActor.assumeIsolated { Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().action() }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
