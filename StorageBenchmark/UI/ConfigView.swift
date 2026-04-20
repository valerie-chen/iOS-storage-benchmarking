import SwiftUI

struct ConfigView: View {
    @Binding var config: BenchmarkConfig
    @ObservedObject var runner: BenchmarkRunner

    var body: some View {
        Form {
            Section("Backend") {
                Picker("Strategy", selection: $config.backend) {
                    ForEach(Backend.allCases) { b in
                        Text(b.displayName).tag(b)
                    }
                }
                #if os(macOS)
                .pickerStyle(.radioGroup)
                .labelsHidden()
                #else
                .pickerStyle(.segmented)
                #endif
            }

            Section("Flush Mode") {
                Picker("Flush Mode", selection: $config.flushMode) {
                    ForEach(FlushMode.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                #if os(macOS)
                .pickerStyle(.radioGroup)
                .labelsHidden()
                #else
                .pickerStyle(.inline)
                .labelsHidden()
                #endif
            }

            Section("Workload") {
                Picker("Workload", selection: $config.workload) {
                    ForEach(Workload.allCases) { w in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.displayName)
                            Text(workloadDetail(w))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(w)
                    }
                }
                #if os(macOS)
                .pickerStyle(.radioGroup)
                .labelsHidden()
                #else
                .pickerStyle(.inline)
                .labelsHidden()
                #endif
            }

            Section {
                RunControlView(runner: runner, config: config)
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle("Configure")
        .disabled(runner.isRunning)
    }

    private func workloadDetail(_ w: Workload) -> String {
        let sizes = w.payloadSizes.map(\.bytesFormatted).joined(separator: ", ")
        return "\(sizes) · \(w.writesPerTrial) writes × \(w.trials) trials"
    }
}
