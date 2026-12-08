import SwiftUI

struct ConfettiBurstView: View {
    @State private var animate = false

    private let colors: [Color] = [.orange, .pink, .yellow, .green, .purple, .blue]

    var body: some View {
        ZStack {
            ForEach(0..<28, id: \.self) { i in
                let angle = Double(i) * (360.0 / 28.0) * .pi / 180.0
                let radius: CGFloat = animate ? CGFloat(90 + (i % 4) * 35) : 6
                let x = cos(angle) * radius
                let y = sin(angle) * radius + (animate ? 40 : 0)

                RoundedRectangle(cornerRadius: 2)
                    .fill(colors[i % colors.count])
                    .frame(width: i % 2 == 0 ? 8 : 6, height: i % 2 == 0 ? 12 : 8)
                    .rotationEffect(.degrees(animate ? Double(i * 45) : 0))
                    .offset(x: x, y: y)
                    .opacity(animate ? 0 : 1)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 1.15)) {
                animate = true
            }
        }
    }
}
