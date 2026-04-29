import SwiftUI

struct ConfigView: View {
    @Binding var config: BenchmarkConfig
    @ObservedObject var runner: BenchmarkRunner

    @State private var isSuiteMode = false
    @State private var suiteConfig = SuiteConfig()

    var body: some View {
        Form {
            Section {
                Picker("Mode", selection: $isSuiteMode) {
                    Text("Single Run").tag(false)
                    Text("Suite").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if isSuiteMode {
                suiteContent
            } else {
                singleContent
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle("Configure")
        .disabled(runner.isRunning)
    }

    // MARK: - Single Run

    @ViewBuilder
    private var singleContent: some View {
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

    // MARK: - Suite Run

    @ViewBuilder
    private var suiteContent: some View {
        Section("Backends") {
            ForEach(Backend.allCases) { b in
                Toggle(b.displayName, isOn: backendBinding(b))
            }
        }

        Section("Flush Modes") {
            ForEach(FlushMode.allCases) { m in
                Toggle(m.displayName, isOn: flushModeBinding(m))
            }
        }

        Section("Workloads") {
            ForEach(Workload.allCases) { w in
                Toggle(isOn: workloadBinding(w)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.displayName)
                        Text(workloadDetail(w))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }

        Section("Repetitions") {
            Stepper(
                "\(suiteConfig.repetitions) run\(suiteConfig.repetitions == 1 ? "" : "s") per configuration",
                value: $suiteConfig.repetitions,
                in: 1...20
            )
        }

        Section {
            suiteRunControl
        }
    }

    @ViewBuilder
    private var suiteRunControl: some View {
        VStack(spacing: 10) {
            if runner.isRunning {
                ProgressView(value: runner.progress) {
                    Text(runner.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .progressViewStyle(.linear)
            } else {
                let combos = suiteConfig.combinations.count
                Button {
                    Task { await runner.runSuite(suiteConfig) }
                } label: {
                    Label(suiteButtonLabel, systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(combos == 0)

                if combos == 0 {
                    Text("Select at least one option in each category.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if !runner.statusMessage.isEmpty {
                    Text(runner.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var suiteButtonLabel: String {
        let combos = suiteConfig.combinations.count
        guard combos > 0 else { return "Run Suite" }
        let reps = suiteConfig.repetitions
        return "Run \(combos) Configuration\(combos == 1 ? "" : "s") × \(reps)"
    }

    // MARK: - Bindings

    private func backendBinding(_ b: Backend) -> Binding<Bool> {
        Binding(
            get: { suiteConfig.backends.contains(b) },
            set: { if $0 { suiteConfig.backends.insert(b) } else { suiteConfig.backends.remove(b) } }
        )
    }

    private func flushModeBinding(_ m: FlushMode) -> Binding<Bool> {
        Binding(
            get: { suiteConfig.flushModes.contains(m) },
            set: { if $0 { suiteConfig.flushModes.insert(m) } else { suiteConfig.flushModes.remove(m) } }
        )
    }

    private func workloadBinding(_ w: Workload) -> Binding<Bool> {
        Binding(
            get: { suiteConfig.workloads.contains(w) },
            set: { if $0 { suiteConfig.workloads.insert(w) } else { suiteConfig.workloads.remove(w) } }
        )
    }

    private func workloadDetail(_ w: Workload) -> String {
        let sizes = w.payloadSizes.map(\.bytesFormatted).joined(separator: ", ")
        return "\(sizes) · \(w.writesPerTrial) writes × \(w.trials) trials"
    }
}
