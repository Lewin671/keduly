import SwiftUI

/// Creating a project, or changing its name, colour, area and notes.
struct ProjectEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    let project: Project?
    @State private var name: String
    @State private var color: ProjectColor?
    @State private var areaId: String?
    @State private var notes: String
    @State private var error: String?

    init(project: Project?, area: String? = nil) {
        self.project = project
        _name = State(initialValue: project?.name ?? "")
        _color = State(initialValue: project?.color)
        _areaId = State(initialValue: project?.areaId ?? area)
        _notes = State(initialValue: project?.notes ?? "")
    }

    var body: some View {
        Form {
            TextField(L("project.name"), text: $name)
            LabeledContent(L("project.color")) {
                HStack(spacing: 8) {
                    ForEach(ProjectColor.allCases, id: \.self) { option in
                        Button { color = option } label: {
                            Circle().fill(Palette.project(option)).frame(width: 18, height: 18)
                                .overlay { if color == option { Image(systemName: "checkmark").font(.app(9, .bold)).foregroundStyle(.white) } }
                        }
                        .buttonStyle(.plain).help(L("color." + option.rawValue)).accessibilityLabel(L("color." + option.rawValue))
                        .accessibilityAddTraits(color == option ? .isSelected : [])
                    }
                }
            }
            if !model.areas.isEmpty {
                Picker(L("project.area"), selection: $areaId) {
                    Text(L("area.none")).tag(String?.none)
                    ForEach(model.areas) { Text($0.name).tag(String?.some($0.id)) }
                }
            }
            TextField(L("item.notes"), text: $notes, axis: .vertical).lineLimit(3...6)
            if let error { Text(error).foregroundStyle(Palette.red) }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .safeAreaInset(edge: .bottom) {
            SheetButtons(title: project == nil ? L("common.create") : L("common.save"), disabled: name.trimmingCharacters(in: .whitespaces).isEmpty, action: save)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func save() async {
        let name = name.trimmingCharacters(in: .whitespaces), color = color, areaId = areaId, notes = notes
        let result: Result<Project, APIError>
        if let project {
            let patch = ProjectPatch(name: .set(name), color: color.map(Patch.set) ?? .unchanged, areaId: Patch(areaId), notes: .set(notes))
            result = await model.write(inline: true) { try await $0.updateProject(project.id, patch) }
        } else {
            result = await model.write(inline: true) { try await $0.createProject(name: name, color: color, areaId: areaId, notes: notes) }
        }
        switch result {
        case .success(let saved):
            dismiss()
            if project == nil { nav.show(.project(saved.id)) }
        case .failure(let failure): error = failure.message
        }
    }
}

/// The two buttons at the foot of a sheet.
struct SheetButtons: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var disabled = false
    let action: () async -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(L("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
            AsyncButton(title, action: action).keyboardShortcut(.defaultAction).disabled(disabled)
        }
        .padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 4)
    }
}

/// A name and nothing else: an area or a heading, new or renamed.
struct NameEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let request: NameRequest
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            TextField(M("name"), text: $name).textFieldStyle(.roundedBorder)
            if let error { Text(error).font(.app(12)).foregroundStyle(Palette.red) }
        }
        .padding([.horizontal, .top], 20)
        .safeAreaInset(edge: .bottom) { SheetButtons(title: L("common.save"), disabled: trimmed.isEmpty, action: save).padding(.top, 8) }
        .frame(width: 340)
        .onAppear {
            switch request {
            case .renameArea(let area): name = area.name
            case .renameHeading(let heading): name = heading.name
            default: break
            }
        }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private var title: String {
        switch request {
        case .newArea: return M("area.new")
        case .renameArea: return M("area.rename")
        case .newHeading: return M("heading.new")
        case .renameHeading: return M("heading.rename")
        }
    }

    private func save() async {
        let name = trimmed, request = request
        let result = await model.write(inline: true) { api in
            switch request {
            case .newArea: _ = try await api.createArea(name: name)
            case .renameArea(let area): _ = try await api.renameArea(area.id, name: name)
            case .newHeading(let project): _ = try await api.createHeading(projectId: project, name: name)
            case .renameHeading(let heading): _ = try await api.renameHeading(heading.id, name: name)
            }
        }
        switch result {
        case .success: dismiss()
        case .failure(let failure): error = failure.message
        }
    }
}
