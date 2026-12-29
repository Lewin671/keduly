import SwiftUI

struct RowOptions: Equatable {
    /// Left out on the project page, where every row would repeat it.
    var project = true
    /// Left out where the page already says the day.
    var plan = true
    /// Names a plan for today, in a list that is not about a day.
    var today = false
    /// Left out in the matrix, where the quadrant says it.
    var important = true
}

/// One item in a list, or its card when it is open.
struct ItemRow: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var nav
    let source: Item
    var options = RowOptions()
    @State private var hovering = false

    private var item: Item { model.current(source) }

    var body: some View {
        Group {
            if nav.openItem == source.id {
                ItemCard(source: source).padding(.vertical, 6)
            } else {
                row
            }
        }
        .id(source.id)
    }

    private var row: some View {
        let selected = nav.selection.contains(item.id)
        return HStack(alignment: .top, spacing: 10) {
            Checkbox(on: item.isDone, color: model.color(item), label: L("item.complete", item.title)) { await model.toggle(item) }
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                title
                ItemFacts(item: item, showProject: options.project)
            }
            Spacer(minLength: 8)
            ItemWhen(item: item, showPlan: options.plan, showToday: options.today)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 30)
        .background(selected ? Palette.tint.opacity(nav.listFocused ? 0.2 : 0.11) : hovering ? Palette.fill.opacity(0.6) : .clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .gesture(TapGesture(count: 2).onEnded { nav.open(item.id) })
        .simultaneousGesture(TapGesture().onEnded {
            let keys = NSEvent.modifierFlags
            nav.click(item.id, extending: keys.contains(.shift), toggling: keys.contains(.command))
        })
        .onDrag {
            let items = nav.selection.contains(item.id) ? nav.selected.map(model.current) : [item]
            return DragSession.start(.items(items), text: items.map(\.title).joined(separator: "\n"))
        }
        .contextMenu { ItemMenu(items: nav.selection.contains(item.id) ? nav.selected.map(model.current) : [item], canOpen: true, target: nav) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { nav.open(item.id) }
        .accessibilityIdentifier("item-\(item.title)")
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if options.important && item.important && !item.isDone { Text("!").fontWeight(.heavy).foregroundStyle(Palette.orange).accessibilityLabel(L("item.important")) }
            Text(item.title).foregroundStyle(item.isDone ? Palette.label2 : Palette.label).strikethrough(item.isDone).lineLimit(2)
        }
        .font(.app(13.5))
    }
}

/// Under the title, on one line: project, estimate, tomatoes or time spent, deadline. The project
/// name gives way first.
struct ItemFacts: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var showProject = true

    private struct Fact {
        let text: String
        var tomato = false
        var hot = false
    }

    var body: some View {
        let project = showProject ? model.project(item.projectId) : nil
        let facts = facts
        if project != nil || !facts.isEmpty {
            HStack(spacing: 4) {
                if let project { Text(project.name).lineLimit(1) }
                ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                    if index > 0 || project != nil { Text("·").foregroundStyle(Palette.label3) }
                    if fact.tomato { TomatoMark(size: 11) }
                    Text(fact.text).foregroundStyle(fact.hot ? Palette.red : Palette.label2).fixedSize()
                }
            }
            .font(.app(11.5)).foregroundStyle(Palette.label2)
        }
    }

    private var facts: [Fact] {
        var out: [Fact] = []
        let spent = item.focus
        if item.isDone {
            if spent.minutes > 0 { out.append(Fact(text: L("focus.took", Format.span(spent.minutes)))) }
            if spent.tomatoes > 0 { out.append(Fact(text: String(spent.tomatoes), tomato: true)) }
            return out
        }
        if let estimate = item.estimateMinutes { out.append(Fact(text: Format.dur(estimate))) }
        if spent.tomatoes > 0 {
            let need = FocusMath.tomatoesNeeded(estimateMinutes: item.estimateMinutes, tomatoMinutes: model.user?.focusMinutes ?? 25)
            out.append(Fact(text: need > 0 ? "\(spent.tomatoes)/\(need)" : String(spent.tomatoes), tomato: true))
        } else if spent.minutes > 0 {
            out.append(Fact(text: L("focus.used", Format.span(spent.minutes))))
        }
        if let due = ItemText.due(item, today: model.today) { out.append(Fact(text: due.text, hot: due.hot)) }
        return out
    }
}

/// On the right, only when it will be done: the time, the day, a proposal, or the countdown.
struct ItemWhen: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var showPlan = true
    var showToday = false

    var body: some View {
        HStack(spacing: 10) {
            if !item.isDone {
                if let focus = model.focus, focus.state == .work, let session = focus.session, session.itemId == item.id {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        HStack(spacing: 4) {
                            MiniRing(color: Palette.tint, fraction: FocusMath.fractionLeft(end: session.end, plannedMinutes: session.plannedMinutes, now: model.serverNow), size: 14)
                            Text(FocusMath.mmss(FocusMath.secondsLeft(end: session.end, now: model.serverNow))).monospacedDigit()
                        }
                        .foregroundStyle(Palette.tint).fontWeight(.semibold)
                    }
                } else if let suggestion = item.suggestion {
                    PendingTag(text: L("item.pending", Format.whenLabel(suggestion.start, zone: model.zone, today: model.today)))
                } else if let block = item.block, model.zone.day(of: block.start) >= model.today {
                    Text(Format.whenLabel(block.start, zone: model.zone, today: model.today)).foregroundStyle(Palette.label2)
                } else if showPlan, let planned = ItemText.planned(item, today: model.today, showToday: showToday) {
                    Text(planned).foregroundStyle(Palette.label2)
                }
            }
        }
        .font(.app(12)).lineLimit(1).fixedSize().padding(.top, 1)
    }
}

struct ItemRows: View {
    let items: [Item]
    var options = RowOptions()

    var body: some View {
        ForEach(items) { ItemRow(source: $0, options: options) }
    }
}
