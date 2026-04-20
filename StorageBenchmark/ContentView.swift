import SwiftUI

struct ContentView: View {
    @StateObject private var runner = BenchmarkRunner()
    @State private var config = BenchmarkConfig()

    var body: some View {
        TabView {
            NavigationStack {
                ConfigView(config: $config, runner: runner)
            }
            .tabItem { Label("Run", systemImage: "play.circle") }

            NavigationStack {
                ResultsView(runner: runner)
            }
            .tabItem { Label("Results", systemImage: "chart.bar.xaxis") }
        }
    }
}

#Preview {
    ContentView()
}
