import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let kedulyItem = UTType(exportedAs: "io.github.lewin671.keduly.item")
}

/// What is being dragged inside the app. The pasteboard only says that it is ours; targets need the
/// items themselves while the pointer is still moving, to draw where they would land.
@MainActor
enum DragSession {
    enum Payload {
        case items([Item])
        case event(Event)
    }

    private(set) static var payload: Payload?

    static var items: [Item] { if case .items(let items) = payload { return items } else { return [] } }

    static func start(_ payload: Payload, text: String) -> NSItemProvider {
        self.payload = payload
        // As text for other apps, as an item only for this one.
        let provider = NSItemProvider(object: text as NSString)
        provider.registerDataRepresentation(forTypeIdentifier: UTType.kedulyItem.identifier, visibility: .ownProcess) { done in
            done(Data(), nil)
            return nil
        }
        return provider
    }
}

/// Dropping items on a list of the sidebar files or plans them.
struct DropOnList: ViewModifier {
    @Environment(AppModel.self) private var model
    let list: ListRoute
    @State private var targeted = false

    private var takes: Bool {
        switch list {
        case .today, .inbox, .project: return true
        default: return false
        }
    }

    func body(content: Content) -> some View {
        if takes {
            content
                .background { if targeted { RoundedRectangle(cornerRadius: 6).fill(Palette.tint.opacity(0.25)).padding(.horizontal, -6).padding(.vertical, -3) } }
                .onDrop(of: [.kedulyItem], isTargeted: $targeted) { _ in
                    let items = DragSession.items
                    guard !items.isEmpty else { return false }
                    Task {
                        switch list {
                        case .today: await model.plan(items, on: model.today)
                        case .inbox: await model.move(items, to: nil)
                        case .project(let id): await model.move(items, to: id)
                        default: break
                        }
                    }
                    return true
                }
        } else {
            content
        }
    }
}
