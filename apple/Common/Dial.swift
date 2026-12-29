import SwiftUI

/// The dial, after Apple's Clock timer: one ring, large light figures, nothing else inside it.
struct Dial<Center: View>: View {
    let color: Color
    let fraction: Double
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Circle().stroke(Palette.fill, lineWidth: 9)
            Circle().trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.5), value: fraction)
            center
        }
        .padding(4.5)
        .frame(width: 272, height: 272)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

struct DialFigures: View {
    let time: String
    let caption: String

    var body: some View {
        VStack(spacing: 4) {
            Text(time).font(.app(72, .ultraLight)).monospacedDigit().tracking(-2)
                .accessibilityIdentifier("dial-time")
            Text(caption).font(.app(13)).foregroundStyle(Palette.label2)
        }
    }
}

/// The round: one mark per tomato, filled as they are earned, and how far the long rest is.
struct RoundMarks: View {
    let focus: Focus

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<max(1, focus.roundSize), id: \.self) { index in
                TomatoMark(filled: index < focus.roundDone, size: 22)
            }
            Text(text).font(.app(13)).foregroundStyle(Palette.label2).padding(.leading, 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(focus.roundDone)/\(focus.roundSize) \(text)")
    }

    private var text: String {
        if focus.roundDone >= focus.roundSize { return L("focus.roundDone") }
        if focus.roundDone == 0 { return L("focus.roundSize", focus.roundSize) }
        return L("focus.roundLeft", focus.roundSize - focus.roundDone)
    }
}
