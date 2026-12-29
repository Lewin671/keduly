import SwiftUI

/// A new item. Only the title is required; the chips are optional.
struct NewItemSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let context: NewItemContext

    @State private var title = ""
    @State private var today = false
    @State private var due: Day?
    @State private var pickingDue = false
    @State private var estimate: Int?
    @State private var projectId: String?
    @State private var important = false
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(L("common.cancel")) { dismiss() }
                Spacer()
                Text(L("item.new")).font(.app(17, .semibold))
                Spacer()
                Button(L("common.add")) { Task { await add() } }
                    .fontWeight(.semibold)
                    .disabled(busy || trimmed.isEmpty)
                    .accessibilityIdentifier("new-item-add")
            }
            .frame(height: 48)
            .padding(.horizontal, 4)

            TextField(L("item.placeholder"), text: $title, axis: .vertical)
                .font(.app(22, .semibold))
                .lineLimit(1...3)
                .focused($focused)
                .submitLabel(.done)
                .onChange(of: title) { _, new in
                    // Return adds the item; a title has no line breaks.
                    if new.contains("\n") {
                        title = new.replacingOccurrences(of: "\n", with: "")
                        Task { await add() }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, 8)
                .accessibilityIdentifier("new-item-title")

            if let error {
                Text(error).font(.app(13)).foregroundStyle(Palette.red).padding(.horizontal, 4).padding(.top, 6)
            }

            FlowLayout(spacing: 8) {
                chip("star", L("day.today"), set: today) { today.toggle() }
                    .accessibilityIdentifier("chip-today")
                Menu {
                    Button(L("day.today")) { due = model.today }
                    Button(L("day.tomorrow")) { due = model.today.adding(days: 1) }
                    Button(L("due.inAWeek")) { due = model.today.adding(days: 7) }
                    Button(L("due.pick")) { due = due ?? model.today; pickingDue = true }
                    if due != nil { Button(L("common.clear"), role: .destructive) { due = nil; pickingDue = false } }
                } label: {
                    chipLabel("flag", due.map { L("due.label", Format.dayLabel($0, today: model.today)) } ?? L("field.due"), set: due != nil)
                }
                .accessibilityIdentifier("chip-due")
                Menu {
                    ForEach(Estimates.presets, id: \.self) { minutes in
                        Button(Format.dur(minutes)) { estimate = minutes }
                    }
                    if estimate != nil { Button(L("common.clear"), role: .destructive) { estimate = nil } }
                } label: {
                    chipLabel("clock", estimate.map(Format.dur) ?? L("field.estimate"), set: estimate != nil)
                }
                .accessibilityIdentifier("chip-estimate")
                Menu {
                    Button(L("nav.inbox")) { projectId = nil }
                    ForEach(model.projects) { project in
                        Button(project.name) { projectId = project.id }
                    }
                } label: {
                    chipLabel("tray", model.project(projectId)?.name ?? L("nav.inbox"), set: projectId != nil)
                }
                .accessibilityIdentifier("chip-project")
                chip("exclamationmark", L("item.important"), set: important, symbolTint: Palette.orange) { important.toggle() }
                    .accessibilityIdentifier("chip-important")
            }
            .padding(.horizontal, 4)
            .padding(.top, 14)

            if pickingDue, due != nil {
                DatePicker(L("due.date"), selection: dayBinding, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Palette.grouped)
        .presentationDetents(pickingDue ? [.large] : [.height(230), .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            projectId = context.projectId
            today = context.today
            focused = true
        }
    }

    private var dayBinding: Binding<Date> {
        Binding(
            get: { model.zone.date(on: due ?? model.today, minutes: 12 * 60) },
            set: { due = model.zone.day(of: $0) }
        )
    }

    private func chip(_ symbol: String, _ text: String, set: Bool, symbolTint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(symbol, text, set: set, symbolTint: symbolTint) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(set ? .isSelected : [])
    }

    private func chipLabel(_ symbol: String, _ text: String, set: Bool, symbolTint: Color? = nil) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.app(13, .medium))
                .foregroundStyle(set ? symbolTint ?? Palette.label : Palette.label2)
            Text(text).font(.app(15)).lineLimit(1)
        }
        .foregroundStyle(set ? Palette.label : Palette.label2)
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .frame(maxWidth: 240)
        .background(Palette.cell, in: Capsule())
        .contentShape(Capsule())
    }

    private func add() async {
        guard !busy, !trimmed.isEmpty else { return }
        busy = true
        defer { busy = false }
        let item = NewItem(title: trimmed, projectId: projectId, estimateMinutes: estimate, plannedDate: today ? model.today : nil,
                           dueDate: due, important: important ? true : nil)
        switch await model.write(inline: true, { try await $0.createItem(item) }) {
        case .success: dismiss()
        case .failure(let failure): error = failure.status == 400 ? failure.message : nil
        }
    }
}
