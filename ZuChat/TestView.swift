import SwiftUI

/// Proves that a build reaches the phone. Replaced by the real app.
struct TestView: View {
    @State private var taps = 0
    @State private var drag = CGSize.zero

    var body: some View {
        ZStack {
            LinearGradient(colors: [.indigo, .teal, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(spacing: 24) {
                Text("ZuChat")
                    .font(.largeTitle.bold())
                Text("The test build works")
                Text("Drag me")
                    .font(.title2)
                    .padding(28)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
                    .offset(drag)
                    .gesture(
                        DragGesture()
                            .onChanged { drag = $0.translation }
                            .onEnded { _ in withAnimation(.bouncy) { drag = .zero } }
                    )
                Button("Tapped \(taps) times") { taps += 1 }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .sensoryFeedback(.impact, trigger: taps)
            }
            .foregroundStyle(.white)
        }
    }
}

#Preview {
    TestView()
}
