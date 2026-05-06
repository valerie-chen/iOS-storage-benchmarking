import SwiftUI

struct ContentView: View {
    @StateObject private var runner = BenchmarkRunner()
    @State private var config = BenchmarkConfig()
    #if os(macOS)
    @State private var selection: AppPanel? = .run
    #endif

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: $selection) {
                Label("Run",       systemImage: "play.circle"   ).tag(AppPanel.run)
                Label("Results",   systemImage: "chart.bar.xaxis").tag(AppPanel.results)
                Label("Analytics", systemImage: "waveform.path.ecg").tag(AppPanel.analysis)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 140, ideal: 160)
        } detail: {
            switch selection ?? .run {
            case .run:      ConfigView(config: $config, runner: runner)
            case .results:  ResultsView(runner: runner)
            case .analysis: AnalyticsView(runner: runner)
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .task { await runner.loadPersistedResults() }
        #else
        TabView {
            NavigationStack {
                ConfigView(config: $config, runner: runner)
            }
            .tabItem { Label("Run", systemImage: "play.circle") }

            NavigationStack {
                ResultsView(runner: runner)
            }
            .tabItem { Label("Results", systemImage: "chart.bar.xaxis") }

            NavigationStack {
                AnalyticsView(runner: runner)
            }
            .tabItem { Label("Analytics", systemImage: "waveform.path.ecg") }
        }
        .task { await runner.loadPersistedResults() }
        #endif
    }
}

#if os(macOS)
enum AppPanel: Hashable { case run, results, analysis }
#endif

#Preview { ContentView() }
