import SwiftUI

/// The dial, after Apple's Clock timer: one ring, large light figures, nothing else inside it.
struct Dial<Center: View>: View {
    let color: Color
    let fraction: Double
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Circle().stroke(Palette.fill, lineWidth: 6)
            // Nothing running: the track alone, without the dot a round cap would leave.
            if fraction > 0 {
                Circle().trim(from: 0, to: min(1, fraction))
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.5), value: fraction)
            }
            center
        }
        .padding(3)
        .frame(width: 272, height: 272)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

struct DialFigures: View {
    let time: String
    var caption: String?

    var body: some View {
        VStack(spacing: 4) {
            Text(time).font(.app(72, .ultraLight)).monospacedDigit().tracking(-2)
                .accessibilityIdentifier("dial-time")
            if let caption { Text(caption).font(.app(13)).foregroundStyle(Palette.label2) }
        }
    }
}

/// The round: one mark per tomato, filled as they are earned.
struct RoundMarks: View {
    let focus: Focus

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<max(1, focus.roundSize), id: \.self) { index in
                TomatoMark(filled: index < focus.roundDone, size: 22)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(focus.roundDone)/\(focus.roundSize)")
    }
}
