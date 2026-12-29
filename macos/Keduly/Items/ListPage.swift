import SwiftUI

/// A page of items: one centred column that scrolls, with the keyboard working on its rows.
struct ListPage<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    var failed = false
    var width: CGFloat = 760
    /// The items on the page in the order they are drawn, for the arrows and ⇧-click.
    let items: [Item]
    let retry: () async -> Void
    @ViewBuilder let content: Content
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if failed || model.unreachable { ErrorLine { await retry(); await model.poll() } }
                    content
                }
                .frame(maxWidth: width)
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .padding(.bottom, 60)
                .frame(maxWidth: .infinity)
            }
            // A click beside or below the rows closes the card and drops the selection.
            .contentShape(Rectangle())
            .onTapGesture {
                nav.closeCard()
                nav.clearSelection()
                focused = true
            }
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(phases: [.down, .repeat]) { press in key(press, proxy) }
            .onChange(of: focused) { _, new in nav.listFocused = new }
            .onChange(of: nav.selection) { if nav.openItem == nil && nav.draft == nil && !nav.selection.isEmpty { focused = true } }
            // The keys come back to the list once nothing takes text: no card, no draft, no search field.
            .onChange(of: nav.openItem == nil && nav.draft == nil) { _, closed in if closed && !nav.typingSearch { focused = true } }
            .onChange(of: nav.searching) { _, searching in if !searching && nav.openItem == nil && nav.draft == nil { focused = true } }
            .onChange(of: nav.draft) { _, draft in if draft != nil { withAnimation { proxy.scrollTo("draft") } } }
        }
        .onAppear { focused = nav.search.isEmpty && !nav.searching }
        .onDisappear { nav.listFocused = false; nav.visible = [] }
        .onChange(of: items, initial: true) { _, new in
            nav.nowShows(new)
        }
    }

    /// Bare keys only reach here while the list itself has the focus, never from a text field.
    private func key(_ press: KeyPress, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard focused, nav.openItem == nil, nav.draft == nil else { return .ignored }
        let shift = press.modifiers.contains(.shift)
        switch press.key {
        case .downArrow, .upArrow:
            guard let id = nav.move(press.key == .downArrow ? 1 : -1, extending: shift) else { return .handled }
            proxy.scrollTo(id)
        case .return:
            guard nav.selection.count == 1, let id = nav.selection.first else { return .ignored }
            nav.open(id)
        case .space:
            guard !nav.selection.isEmpty else { return .ignored }
            let items = nav.selected
            Task { await model.toggle(items) }
        case .escape:
            nav.clearSelection()
        case "a" where press.modifiers.contains(.command):
            nav.selectAll()
        default: return .ignored
        }
        return .handled
    }
}

/// The card of the item being added, where the page wants it.
struct DraftSlot: View {
    @Environment(Navigator.self) private var nav
    var heading: String?

    var body: some View {
        if let draft = nav.draft, draft.headingId == heading {
            NewItemForm(context: draft, style: .card, close: { nav.closeCard() }).padding(.vertical, 6).id("draft")
        }
    }
}

struct Waiting: View {
    var body: some View { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 80) }
}
