import SwiftUI

/// Run button + progress bar, embedded inside ConfigView's form.
struct RunControlView: View {
    @ObservedObject var runner: BenchmarkRunner
    let config: BenchmarkConfig

    var body: some View {
        VStack(spacing: 10) {
            if runner.isRunning {
                ProgressView(value: runner.progress) {
                    Text(runner.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .progressViewStyle(.linear)
            } else {
                Button {
                    Task { await runner.run(config: config) }
                } label: {
                    Label("Run Benchmark", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                if !runner.statusMessage.isEmpty {
                    Text(runner.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
