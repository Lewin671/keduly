import SwiftUI

/// What is waiting for an answer, then every recent change, each of which can be undone.
struct ActivityPanel: View {
    @Environment(AppModel.self) private var model

    private struct Content: Sendable {
        var suggestions: [Suggestion]
        var activities: [Activity]
        var cursor: String?
    }

    @State private var loader = Loader<Content>()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if loader.failed { ErrorLine(retry: load) }
                if let content = loader.value {
                    if content.suggestions.isEmpty && content.activities.isEmpty { Blank(title: L("activity.empty"), text: L("activity.emptyTip"), top: 60) }
                    if !content.suggestions.isEmpty {
                        SectionHeader(title: L("activity.todo"), count: String(content.suggestions.count), line: false) { EmptyView() } trailing: {
                            if content.suggestions.count > 1 {
                                AsyncButton(L("activity.acceptAll")) { _ = await model.write { try await $0.acceptAllSuggestions() } }.buttonStyle(.link).font(.app(12))
                            }
                        }
                        ForEach(content.suggestions) { suggestion in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(suggestion.title).font(.app(13, .medium))
                                SuggestionCard(title: SuggestionText.what(suggestion, zone: model.zone, today: model.today), reason: suggestion.reason,
                                               actor: "\(suggestion.actor.name) · \(Format.stamp(suggestion.createdAt, zone: model.zone, today: model.today))", id: suggestion.id)
                            }
                            .padding(.vertical, 6)
                        }
                    }
                    if !content.activities.isEmpty {
                        SectionHeader(L("activity.recent"), line: false).padding(.top, content.suggestions.isEmpty ? 0 : 14)
                        ForEach(content.activities) { row($0); Divider() }
                        if let cursor = content.cursor { MoreLink(title: L("activity.older"), indent: 0) { await more(cursor) } }
                    }
                } else if !loader.failed {
                    Waiting()
                }
            }
            .padding(16)
        }
        .frame(width: 380, height: 480)
        .task(id: model.dataVersion) { await load() }
    }

    private func row(_ activity: Activity) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.summary).font(.app(13)).foregroundStyle(activity.undone ? Palette.label2 : Palette.label).strikethrough(activity.undone)
                if let reason = activity.reason, !reason.isEmpty { Text(reason).font(.app(12)).foregroundStyle(Palette.label2) }
                Text("\(activity.actor.kind == .user ? L("activity.you") : activity.actor.name) · \(Format.stamp(activity.createdAt, zone: model.zone, today: model.today))").font(.app(11.5)).foregroundStyle(Palette.label2)
            }
            Spacer(minLength: 0)
            let id = activity.id
            if activity.undone {
                AsyncButton(L("activity.redo")) { _ = await model.write { try await $0.redoActivity(id) } }.buttonStyle(.link).font(.app(12))
            } else if activity.undoable {
                AsyncButton(L("activity.undo")) { _ = await model.write { try await $0.undoActivity(id) } }.buttonStyle(.link).font(.app(12))
            }
        }
        .padding(.vertical, 8)
    }

    private func load() async {
        await loader.load(model) { api in
            async let suggestions = api.pendingSuggestions()
            async let page = api.activity(cursor: nil)
            let activity = try await page
            return Content(suggestions: try await suggestions, activities: activity.activities, cursor: activity.nextCursor)
        }
    }

    private func more(_ cursor: String) async {
        guard let page = try? await model.api.activity(cursor: cursor) else { return }
        loader.value?.activities += page.activities
        loader.value?.cursor = page.nextCursor
    }
}
