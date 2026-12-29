import SwiftUI

/// A new item: a title and optional chips. In a list it stays for the next one; in the quick entry
/// panel it closes after one.
struct NewItemForm: View {
    enum Style { case card, panel }

    @Environment(AppModel.self) private var model
    let context: NewItemContext
    let style: Style
    let close: () -> Void
    var added: (Item) -> Void = { _ in }

    @State private var title = ""
    @State private var notes = ""
    @State private var planned: Day?
    @State private var evening = false
    @State private var due: Day?
    @State private var estimate: Int?
    @State private var projectId: String?
    @State private var important = false
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focus: Field?

    private enum Field { case title, notes }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.label3, lineWidth: 1.4).frame(width: 16, height: 16).padding(.top, style == .panel ? 4 : 2)
                VStack(alignment: .leading, spacing: 6) {
                    TextField(L("item.placeholder"), text: $title).font(.app(style == .panel ? 18 : 15, .semibold)).focused($focus, equals: .title).onSubmit(add)
                    TextField(L("item.notes"), text: $notes, axis: .vertical).font(.app(13)).foregroundStyle(Palette.label2).lineLimit(1...6).focused($focus, equals: .notes)
                }
                .textFieldStyle(.plain)
            }
            if let error { Text(error).font(.app(12)).foregroundStyle(Palette.red).padding(.leading, 26).padding(.top, 6) }
            HStack(alignment: .bottom) {
                FlowLayout(spacing: 6) {
                    planChip
                    dueChip
                    EstimateChip(minutes: estimate, allowsCustom: style == .card) { estimate = $0 }
                    ProjectChip(projectId: projectId) { projectId = $0 }
                    ImportantChip(on: important) { important.toggle() }
                }
                Button(L("common.add"), action: add)
                    .buttonStyle(.borderedProminent).tint(Palette.tintFill).controlSize(style == .panel ? .regular : .small)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(busy || trimmed.isEmpty)
            }
            .padding(.leading, 20).padding(.top, 12)
        }
        .padding(style == .panel ? 18 : 14)
        .background {
            if style == .card {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.card)
                    .shadow(color: .black.opacity(0.16), radius: 9, y: 3)
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5))
            }
        }
        // The list behind closes on a click; one between the card's controls goes back to the text.
        .contentShape(Rectangle())
        .onTapGesture { if focus == nil { focus = .title } }
        .onExitCommand(perform: close)
        .onAppear {
            clear()
            focus = .title
        }
        // Left without a word typed, the panel has no more to do.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if style == .panel, note.object is QuickEntry.Panel, trimmed.isEmpty, notes.isEmpty { close() }
        }
        .accessibilityIdentifier("new-item")
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var planChip: some View {
        let today = model.today
        return Menu {
            Button(L("day.today")) { planned = today; evening = false }
            Button(L("when.tonight")) { planned = today; evening = true }
            Button(L("day.tomorrow")) { planned = today.adding(days: 1); evening = false }
            Button(L("due.inAWeek")) { planned = today.adding(days: 7); evening = false }
            if planned != nil {
                Divider()
                Button(L("common.clear")) { planned = nil; evening = false }
            }
        } label: {
            ChipLabel(symbol: "calendar", text: planned.map { evening ? L("when.tonight") : Format.dayLabel($0, today: today) } ?? L("when.title"), set: planned != nil)
        }
        .chipMenu()
    }

    private var dueChip: some View {
        let today = model.today
        return Menu {
            Button(L("day.today")) { due = today }
            Button(L("day.tomorrow")) { due = today.adding(days: 1) }
            Button(L("due.inAWeek")) { due = today.adding(days: 7) }
            if due != nil {
                Divider()
                Button(L("common.clear")) { due = nil }
            }
        } label: {
            ChipLabel(symbol: "flag", text: due.map { L("due.label", Format.dayLabel($0, today: today)) } ?? L("field.due"), set: due != nil)
        }
        .chipMenu()
    }

    private func clear() {
        title = ""
        notes = ""
        planned = context.today ? model.today : nil
        evening = false
        due = nil
        estimate = nil
        projectId = context.projectId
        important = false
        error = nil
    }

    private func add() {
        // Return on an empty title ends adding, as an empty line would.
        guard !trimmed.isEmpty else { return close() }
        guard !busy else { return }
        busy = true
        let heading = projectId == context.projectId ? context.headingId : nil
        let item = NewItem(title: trimmed, projectId: projectId, headingId: heading, notes: notes.isEmpty ? nil : notes, estimateMinutes: estimate,
                           plannedDate: planned, evening: evening ? true : nil, dueDate: due, important: important ? true : nil)
        Task {
            defer { busy = false }
            switch await model.write(inline: true, { try await $0.createItem(item) }) {
            case .success(let created):
                added(created)
                if style == .card { clear(); focus = .title } else { close() }
            case .failure(let failure):
                // The panel stays open with what was typed: nothing is lost when the server is away.
                error = failure.message
            }
        }
    }
}
