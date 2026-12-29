import SwiftUI

/// The rounded square that ticks an item or habit occurrence.
struct Checkbox: View {
    let on: Bool
    var skipped = false
    var disabled = false
    var color: Color = Palette.tint
    var size: CGFloat = 16
    let label: String
    let action: () async -> Void
    @State private var busy = false
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Button {
            guard !busy else { return }
            busy = true
            Task {
                await action()
                busy = false
            }
        } label: {
            ZStack {
                shape.fill(on ? color : color.opacity(hovering && !disabled ? 0.14 : 0))
                if skipped && !on {
                    shape.strokeBorder(Palette.label3, style: StrokeStyle(lineWidth: 1.3, dash: [3, 2.5]))
                    Rectangle().fill(Palette.label2).frame(width: size * 0.42, height: 1.5)
                } else {
                    shape.strokeBorder(on ? color : color.opacity(0.65), lineWidth: 1.4)
                }
                if on { Image(systemName: "checkmark").font(.system(size: size * 0.56, weight: .bold)).foregroundStyle(.white) }
            }
            .frame(width: size, height: size)
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-4)
        .onHover { hovering = $0 }
        .disabled(busy || disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
        .accessibilityValue(on ? L("habit.completed") : "")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The dashed box that marks something an agent proposed: "待定 14:00".
struct PendingTag: View {
    let text: String

    var body: some View {
        Text(text).font(.app(11)).foregroundStyle(Palette.label2)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.label3, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            .fixedSize()
    }
}

struct PageTitle<Icon: View, Trailing: View>: View {
    let text: String
    var detail: String?
    @ViewBuilder var icon: Icon
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            icon
            Text(text).font(.app(26, .bold)).tracking(-0.4).lineLimit(2).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(.app(14)).foregroundStyle(Palette.label2).lineLimit(1) }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.bottom, 8)
    }
}

extension PageTitle where Icon == EmptyView, Trailing == EmptyView {
    init(_ text: String, detail: String? = nil) {
        self.init(text: text, detail: detail, icon: { EmptyView() }, trailing: { EmptyView() })
    }
}

/// A heading inside a page: a bold name, a small note, a figure on the right.
struct SectionHeader<Icon: View, Trailing: View>: View {
    let title: String
    var note: String?
    var count: String?
    var color: Color = Palette.label
    var line = true
    @ViewBuilder var icon: Icon
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                icon
                Text(title).font(.app(15, .bold)).foregroundStyle(color).lineLimit(1).layoutPriority(1)
                if let note { Text(note).font(.app(12)).foregroundStyle(Palette.label2).lineLimit(1) }
                Spacer(minLength: 8)
                trailing
                if let count { Text(count).font(.app(12)).monospacedDigit().foregroundStyle(Palette.label2).lineLimit(1) }
            }
            if line { Divider() }
        }
        .padding(.top, line ? 22 : 0)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
    }
}

extension SectionHeader where Icon == EmptyView, Trailing == EmptyView {
    init(_ title: String, note: String? = nil, count: String? = nil, color: Color = Palette.label, line: Bool = true) {
        self.init(title: title, note: note, count: count, color: color, line: line, icon: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String, count: String?, @ViewBuilder icon: () -> Icon) {
        self.init(title: title, count: count, icon: icon, trailing: { EmptyView() })
    }
}

/// An empty page: a heading and a line or two. No illustration and no button.
struct Blank: View {
    let title: String
    let text: String
    var top: CGFloat = 120

    var body: some View {
        VStack(spacing: 5) {
            Text(title).font(.app(17, .semibold))
            Text(text).font(.app(13)).foregroundStyle(Palette.label2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, top)
    }
}

/// "The server cannot be reached", with what is on screen left as it is.
struct ErrorLine: View {
    let retry: () async -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark").foregroundStyle(Palette.label2)
            Text(L("error.network")).foregroundStyle(Palette.label2)
            Spacer()
            AsyncButton(L("common.retry"), action: retry)
        }
        .font(.app(13))
        .padding(.vertical, 6)
    }
}

/// The text link under a list: "显示其余 N 件".
struct MoreLink: View {
    let title: String
    var indent: CGFloat = 34
    let action: () async -> Void

    var body: some View {
        AsyncButton(title, action: action)
            .buttonStyle(.link).font(.app(13)).tint(Palette.tint)
            .padding(.leading, indent).padding(.vertical, 6)
    }
}

/// The capsule buttons of the focus page.
struct CapsuleButtonStyle: ButtonStyle {
    var primary = false
    var color: Color = Palette.tint
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(14, .semibold)).lineLimit(1)
            .padding(.horizontal, 22)
            .frame(minWidth: 120, minHeight: 36)
            .foregroundStyle(primary ? Color.white : Palette.label)
            .background(primary ? color : Palette.fill2, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : enabled ? 1 : 0.45)
    }
}

/// The transient line over a window: a write that failed, or what was just done.
struct HUD: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav

    var body: some View {
        if let text = model.notice ?? nav.hud {
            Text(text).font(.app(13, .medium)).multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .glassEffect(.regular, in: Capsule())
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: text) {
                    AccessibilityNotification.Announcement(text).post()
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled { withAnimation { model.notice = nil; nav.hud = nil } }
                }
        }
    }
}

extension View {
    /// What every window, panel and the menu bar must agree on: dates and times are the account's, not the Mac's.
    func accountEnvironment(_ model: AppModel) -> some View {
        environment(model)
            .environment(\.timeZone, model.zone.timeZone)
            .environment(\.calendar, model.zone.calendar)
            .environment(\.locale, Locale(identifier: "zh-Hans"))
            .tint(Palette.tint)
    }

    /// Shows an alert for the item, with its delete button.
    func deleteAlert<T: Sendable>(_ title: @escaping (T) -> String, text: String? = nil, item: Binding<T?>, delete: @escaping @MainActor (T) async -> Void) -> some View {
        alert(item.wrappedValue.map(title) ?? "", isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }), presenting: item.wrappedValue) { value in
            Button(L("common.delete"), role: .destructive) { Task { await delete(value) } }
            Button(L("common.cancel"), role: .cancel) {}
        } message: { _ in if let text { Text(text) } }
    }
}
