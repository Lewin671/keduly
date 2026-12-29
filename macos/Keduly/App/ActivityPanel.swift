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
                        let plans = content.suggestions.filter { !$0.isDeletion }
                        HStack {
                            Text(L("activity.todo")).font(.app(15, .bold)).accessibilityAddTraits(.isHeader)
                            Spacer()
                            if plans.count > 1 {
                                AsyncButton(L("activity.acceptAll")) { _ = await model.write { try await $0.acceptPlans(content.suggestions) } }.buttonStyle(.link).font(.app(12))
                            }
                        }
                        .padding(.bottom, 4)
                        ForEach(content.suggestions.filter(\.isDeletion) + plans) { waitingRow($0); Divider() }
                    }
                    if !content.activities.isEmpty {
                        Text(L("activity.recent")).font(.app(15, .bold)).accessibilityAddTraits(.isHeader)
                            .padding(.top, content.suggestions.isEmpty ? 0 : 18).padding(.bottom, 4)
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

    private func waitingRow(_ suggestion: Suggestion) -> some View {
        let id = suggestion.id
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.isDeletion ? L("activity.wantsDelete", suggestion.title) : suggestion.title).font(.app(13))
                Text(SuggestionText.detail(suggestion, zone: model.zone, today: model.today)).font(.app(11.5)).foregroundStyle(Palette.label2)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Group {
                AsyncButton(L("suggest.reject")) { _ = await model.write { try await $0.rejectSuggestion(id) } }
                AsyncButton(L(suggestion.isDeletion ? "activity.allow" : "suggest.accept")) { _ = await model.write { try await $0.acceptSuggestion(id) } }
                    .buttonStyle(.borderedProminent).tint(Palette.tintFill)
            }
            .controlSize(.small).fixedSize()
        }
        .padding(.vertical, 8)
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
