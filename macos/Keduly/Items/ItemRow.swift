import SwiftUI

struct RowOptions: Equatable {
    /// Left out on the project page, where every row would repeat it.
    var project = true
    /// Left out where the page already says the day.
    var plan = true
    /// A star on what is planned for today.
    var star = false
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
            ItemWhen(item: item, showPlan: options.plan)
            if hovering && !item.isDone && !running {
                Button { Task { await model.startFocus(on: item, nav) } } label: {
                    Image(systemName: "play.circle").font(.app(15)).foregroundStyle(Palette.label2)
                }
                .buttonStyle(.plain).help(L("focus.start")).accessibilityLabel(L("focus.start"))
            }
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

    private var running: Bool { model.focus?.state == .work && model.focus?.session?.itemId == item.id }

    private var title: some View {
        let starred = options.star && !item.isDone && (item.plannedDate.map { $0 <= model.today } ?? false)
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            if item.important && !item.isDone { Text("!").fontWeight(.heavy).foregroundStyle(Palette.orange).accessibilityLabel(L("item.important")) }
            if starred { Image(systemName: "star.fill").font(.app(10)).foregroundStyle(Palette.star).accessibilityLabel(L("day.today")) }
            Text(item.title).foregroundStyle(item.isDone ? Palette.label2 : Palette.label).strikethrough(item.isDone).lineLimit(2)
        }
        .font(.app(13.5))
    }
}

/// Under the title: project, estimate, tomatoes or time spent.
struct ItemFacts: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var showProject = true

    var body: some View {
        let project = showProject ? model.project(item.projectId) : nil
        let facts = facts
        if project != nil || !facts.isEmpty {
            HStack(spacing: 4) {
                if let project {
                    ColorDot(color: Palette.project(project.color), size: 7)
                    Text(project.name).lineLimit(1)
                }
                ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                    if index > 0 || project != nil { Text("·").foregroundStyle(Palette.label3) }
                    if fact.tomato { TomatoMark(size: 11) }
                    Text(fact.text).fixedSize()
                }
            }
            .font(.app(11.5)).foregroundStyle(Palette.label2)
        }
    }

    private var facts: [(text: String, tomato: Bool)] {
        var out: [(String, Bool)] = []
        let spent = item.focus
        if item.isDone {
            if spent.minutes > 0 { out.append((L("focus.took", Format.span(spent.minutes)), false)) }
            if spent.tomatoes > 0 { out.append((String(spent.tomatoes), true)) }
            return out
        }
        if let estimate = item.estimateMinutes { out.append((Format.dur(estimate), false)) }
        if spent.tomatoes > 0 {
            let need = FocusMath.tomatoesNeeded(estimateMinutes: item.estimateMinutes, tomatoMinutes: model.user?.focusMinutes ?? 25)
            out.append((need > 0 ? "\(spent.tomatoes)/\(need)" : String(spent.tomatoes), true))
        } else if spent.minutes > 0 {
            out.append((L("focus.used", Format.span(spent.minutes)), false))
        }
        return out
    }
}

/// On the right: the deadline with a flag, then when it will be done, or the countdown.
struct ItemWhen: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var showPlan = true

    var body: some View {
        HStack(spacing: 10) {
            if !item.isDone {
                if let due = ItemText.due(item, today: model.today) {
                    HStack(spacing: 3) {
                        Image(systemName: "flag").font(.app(10))
                        Text(due.text)
                    }
                    .foregroundStyle(due.hot ? Palette.red : Palette.label2)
                }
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
                } else if let block = item.block {
                    Text(Format.whenLabel(block.start, zone: model.zone, today: model.today)).foregroundStyle(Palette.label2)
                } else if showPlan, let planned = item.plannedDate, planned != model.today {
                    Text(Format.dayLabel(planned, today: model.today)).foregroundStyle(Palette.label2)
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
