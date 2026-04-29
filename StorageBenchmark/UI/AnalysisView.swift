import SwiftUI

struct AnalysisView: View {
    @ObservedObject var runner: BenchmarkRunner
    @AppStorage("anthropicAPIKey") private var apiKey = ""

    @State private var analysisText = ""
    @State private var isAnalyzing  = false
    @State private var errorMessage: String?
    @State private var editingKey   = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            if let msg = errorMessage {
                errorBanner(msg)
                Divider()
            }
            output
        }
        .navigationTitle("AI Analysis")
        .onAppear { if apiKey.isEmpty { editingKey = true } }
    }

    // MARK: - Top bar

    @ViewBuilder private var topBar: some View {
        HStack(spacing: 12) {
            if editingKey {
                SecureField("Anthropic API key (sk-ant-...)", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    #if os(macOS)
                    .frame(maxWidth: 300)
                    #endif
                Button("Save") { editingKey = false }
                    .disabled(apiKey.isEmpty)
            } else {
                Image(systemName: "key.fill").foregroundStyle(.secondary)
                Text("API key configured")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Change") { editingKey = true }.font(.caption)
            }
            Spacer()
            if isAnalyzing {
                ProgressView().controlSize(.small)
                Button("Stop") { isAnalyzing = false }
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button {
                    Task { await runAnalysis() }
                } label: {
                    Label("Analyze Results", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .disabled(runner.results.isEmpty || apiKey.isEmpty || editingKey)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder private func errorBanner(_ msg: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            Text(msg).font(.caption)
            Spacer()
            Button("Dismiss") { errorMessage = nil }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.red.opacity(0.08))
    }

    // MARK: - Output area

    @ViewBuilder private var output: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if analysisText.isEmpty && !isAnalyzing {
                    ContentUnavailableView(
                        runner.results.isEmpty ? "No Results Yet" : "Ready to Analyze",
                        systemImage: "sparkles",
                        description: Text(
                            runner.results.isEmpty
                                ? "Run a benchmark first, then come back here."
                                : "Press Analyze Results to get AI-powered insights into your data."
                        )
                    )
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    Group {
                        if let attributed = try? AttributedString(markdown: analysisText,
                                                                  options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                            Text(attributed)
                        } else {
                            Text(analysisText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .textSelection(.enabled)

                    Color.clear.frame(height: 1).id("bottom")
                }
            }
            .onChange(of: analysisText) { _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    // MARK: - Run analysis

    private func runAnalysis() async {
        guard !apiKey.isEmpty else { return }
        analysisText = ""
        errorMessage = nil
        isAnalyzing  = true
        defer { isAnalyzing = false }

        let client = AnthropicClient(apiKey: apiKey)
        let system = """
            You are a performance engineering assistant analyzing Apple platform storage benchmark results. \
            Be concise, data-driven, and practical. Use markdown: headers, bold for key takeaways, \
            bullet points for lists. Aim for ~300 words.
            """
        do {
            for try await token in client.stream(buildPrompt(), system: system) {
                guard isAnalyzing else { break }
                analysisText += token
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Prompt builder

    private func buildPrompt() -> String {
        struct Agg {
            var backend: String; var size: Int; var flush: String
            var count = 0
            var p50Sum: Int64 = 0; var p95Sum: Int64 = 0; var p99Sum: Int64 = 0
            var tpSum: Double = 0
        }
        var aggs: [String: Agg] = [:]
        for r in runner.results {
            let key = "\(r.backend)|\(r.payloadSizeBytes)|\(r.flushMode)"
            var a = aggs[key] ?? Agg(backend: r.backend, size: r.payloadSizeBytes, flush: r.flushMode)
            a.count += 1
            a.p50Sum += r.p50Ns; a.p95Sum += r.p95Ns; a.p99Sum += r.p99Ns
            a.tpSum  += r.throughputBytesPerSec
            aggs[key] = a
        }

        let rows = aggs.values
            .sorted {
                if $0.size    != $1.size    { return $0.size    < $1.size    }
                if $0.backend != $1.backend { return $0.backend < $1.backend }
                return $0.flush < $1.flush
            }
            .map { a -> String in
                let n = Int64(a.count)
                return "| \(a.backend) | \(a.size.bytesFormatted) | \(a.flush) | \(a.count) " +
                       "| \((a.p50Sum/n).latencyFormatted) | \((a.p95Sum/n).latencyFormatted) " +
                       "| \((a.p99Sum/n).latencyFormatted) | \((a.tpSum/Double(a.count)).throughputFormatted) |"
            }
            .joined(separator: "\n")

        let device = runner.results.first?.device   ?? "unknown device"
        let os     = runner.results.first?.osVersion ?? "unknown OS"

        return """
        Storage benchmark results from \(device) running \(os).

        | Backend | Size | Flush | Trials | p50 | p95 | p99 | Throughput |
        |---------|------|-------|--------|-----|-----|-----|------------|
        \(rows)

        **Backend descriptions:**
        - `append_log` — every write appended to a single flat file
        - `per_file` — each write is its own uniquely-named file
        - `core_data` — SQLite-backed Core Data; default saves every 100 writes, aggressive saves after every write

        **Flush modes:**
        - `default` — OS-buffered (fast, not crash-durable)
        - `aggressive` — F_FULLFSYNC after every write (physically drains the SSD write cache; slower but durable)

        Please analyze:
        1. Which backend is fastest for small vs large payloads, and why
        2. The latency penalty of durable (aggressive) writes vs buffered (default) writes
        3. Tail latency patterns — is p99 much worse than p50 for any backend?
        4. A concrete recommendation for a developer choosing a storage strategy
        """
    }
}
