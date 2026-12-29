import SwiftUI

// Small drawn parts shared by the apps. Each app brings its own `Palette` and `Font.app`.

/// The tomato mark: filled in tomato red when earned, an outline otherwise.
struct TomatoMark: View {
    var filled = true
    var size: CGFloat = 13

    var body: some View {
        Canvas { context, canvas in
            let k = canvas.width / 24
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var leaves = Path()
            leaves.move(to: point(12, 7.8)); leaves.addLine(to: point(12, 4.2))
            leaves.move(to: point(12, 7.6)); leaves.addQuadCurve(to: point(7.7, 6.3), control: point(10.4, 5.7))
            leaves.move(to: point(12, 7.6)); leaves.addQuadCurve(to: point(16.3, 6.3), control: point(13.6, 5.7))
            if filled {
                let r = 7.6 * k
                context.fill(Path(ellipseIn: CGRect(x: 12 * k - r, y: 14 * k - r, width: r * 2, height: r * 2)), with: .color(Palette.tomato))
                context.stroke(leaves, with: .color(Palette.leaf), style: StrokeStyle(lineWidth: 1.8 * k, lineCap: .round))
            } else {
                let r = 7 * k
                context.stroke(Path(ellipseIn: CGRect(x: 12 * k - r, y: 14 * k - r, width: r * 2, height: r * 2)), with: .color(Palette.label3), lineWidth: 1.5 * k)
                context.stroke(leaves, with: .color(Palette.label3), style: StrokeStyle(lineWidth: 1.5 * k, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A project's progress: a thin circle that fills like a pie.
struct ProgressRing: View {
    let color: Color
    let fraction: Double
    var size: CGFloat = 21

    var body: some View {
        ZStack {
            Circle().strokeBorder(color, lineWidth: size * 0.08)
            Circle().trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(color, lineWidth: size * 0.3)
                .rotationEffect(.degrees(-90))
                .frame(width: size * 0.3, height: size * 0.3)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The small ring of the running timer.
struct MiniRing: View {
    let color: Color
    let fraction: Double
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            Circle().stroke(Palette.fill2, lineWidth: 2.6)
            Circle().trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(1.3)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ColorDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct DashedBar: View {
    let color: Color

    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: geo.size.width / 2, y: 0))
                path.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height))
            }
            .stroke(color, style: StrokeStyle(lineWidth: geo.size.width, dash: [4, 3]))
        }
    }
}

/// A button that runs one request and cannot be pressed again while it is in flight.
struct AsyncButton<Label: View>: View {
    var role: ButtonRole?
    let action: () async -> Void
    @ViewBuilder var label: Label
    @State private var busy = false

    var body: some View {
        Button(role: role) {
            guard !busy else { return }
            busy = true
            Task {
                await action()
                busy = false
            }
        } label: { label }
        .disabled(busy)
    }
}

extension AsyncButton where Label == Text {
    init(_ title: String, role: ButtonRole? = nil, action: @escaping () async -> Void) {
        self.init(role: role, action: action) { Text(title) }
    }
}
