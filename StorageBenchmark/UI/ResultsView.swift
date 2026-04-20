import SwiftUI

struct ResultsView: View {
    @ObservedObject var runner: BenchmarkRunner

    var body: some View {
        Group {
            if runner.results.isEmpty {
                ContentUnavailableView(
                    "No Results Yet",
                    systemImage: "chart.bar.xaxis",
                    description: Text("Run a benchmark from the Run tab.")
                )
            } else {
                List(runner.results) { result in
                    ResultRow(result: result)
                }
                .toolbar {
                    #if os(iOS) || os(tvOS) || os(visionOS)
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear", role: .destructive) {
                            runner.results = []
                        }
                    }
                    #else
                    ToolbarItem(placement: .automatic) {
                        Button("Clear", role: .destructive) {
                            runner.results = []
                        }
                    }
                    #endif
                }
            }
        }
        .navigationTitle("Results (\(runner.results.count))")
    }
}

// MARK: - Row

private struct ResultRow: View {
    let result: BenchmarkResult

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(result.backend.replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(.headline)
                Spacer()
                Text(result.payloadSizeBytes.bytesFormatted)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                badge(result.flushMode)
                badge("trial \(result.trial)")
                Text(result.device)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            HStack(spacing: 18) {
                LatStat(label: "p50", ns: result.p50Ns)
                LatStat(label: "p95", ns: result.p95Ns)
                LatStat(label: "p99", ns: result.p99Ns)
                Spacer()
                Text(result.throughputBytesPerSec.throughputFormatted)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
    }
}

// MARK: - Latency cell

private struct LatStat: View {
    let label: String
    let ns: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(ns.latencyFormatted)
                .font(.caption.monospacedDigit())
        }
    }
}

// MARK: - Formatting helpers

extension Int64 {
    var latencyFormatted: String {
        if self >= 1_000_000_000 { return String(format: "%.2f s",  Double(self) / 1e9) }
        if self >= 1_000_000     { return String(format: "%.1f ms", Double(self) / 1e6) }
        if self >= 1_000         { return String(format: "%.1f µs", Double(self) / 1e3) }
        return "\(self) ns"
    }
}

extension Double {
    var throughputFormatted: String {
        if self >= 1e9 { return String(format: "%.1f GB/s", self / 1e9) }
        if self >= 1e6 { return String(format: "%.1f MB/s", self / 1e6) }
        if self >= 1e3 { return String(format: "%.1f KB/s", self / 1e3) }
        return String(format: "%.0f B/s", self)
    }
}
