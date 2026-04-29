import SwiftUI
import Charts

// MARK: - Chart metric

enum ChartMetric: String, CaseIterable, Identifiable {
    case p50 = "p50"
    case p95 = "p95"
    case p99 = "p99"
    case throughput = "Throughput"

    var id: String { rawValue }
    var yLabel: String { self == .throughput ? "MB/s" : "ms" }

    func value(for r: BenchmarkResult) -> Double {
        switch self {
        case .p50:        return Double(r.p50Ns) / 1e6
        case .p95:        return Double(r.p95Ns) / 1e6
        case .p99:        return Double(r.p99Ns) / 1e6
        case .throughput: return r.throughputBytesPerSec / 1e6
        }
    }
}

// MARK: - Results view

struct ResultsView: View {
    @ObservedObject var runner: BenchmarkRunner

    @State private var filterBackends   = Set(Backend.allCases.map(\.rawValue))
    @State private var filterFlushMode  = "all"
    @State private var filterWorkload   = "all"
    @State private var chartMetric      = ChartMetric.p50

    var body: some View {
        Group {
            if runner.results.isEmpty {
                ContentUnavailableView(
                    "No Results Yet",
                    systemImage: "chart.bar.xaxis",
                    description: Text("Run a benchmark from the Run tab.")
                )
            } else {
                VStack(spacing: 0) {
                    filterBar
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        .background(.bar)
                    Divider()
                    chartSection
                        .padding()
                        .frame(minHeight: 240)
                    Divider()
                    resultsTable
                }
            }
        }
        .navigationTitle("Results (\(runner.results.count))")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button("Clear", role: .destructive) { runner.clearResults() }
            }
        }
    }

    // MARK: - Filtered data

    private var filtered: [BenchmarkResult] {
        runner.results.filter { r in
            filterBackends.contains(r.backend) &&
            (filterFlushMode == "all" || r.flushMode == filterFlushMode) &&
            (filterWorkload  == "all" || r.workload  == filterWorkload)
        }
    }

    private func backendBinding(_ b: Backend) -> Binding<Bool> {
        Binding(
            get: { filterBackends.contains(b.rawValue) },
            set: { on in
                if on { filterBackends.insert(b.rawValue) }
                else  { filterBackends.remove(b.rawValue) }
            }
        )
    }

    // MARK: - Filter bar

    @ViewBuilder private var filterBar: some View {
        #if os(macOS)
        HStack(spacing: 10) {
            Text("Backend:").font(.caption).foregroundStyle(.secondary)
            ForEach(Backend.allCases) { b in
                Toggle(b.displayName, isOn: backendBinding(b))
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }
            filterSeparator
            Text("Flush:").font(.caption).foregroundStyle(.secondary)
            Picker("", selection: $filterFlushMode) {
                Text("All").tag("all")
                ForEach(FlushMode.allCases) { m in Text(m.displayName).tag(m.rawValue) }
            }
            .labelsHidden().fixedSize()
            filterSeparator
            Text("Workload:").font(.caption).foregroundStyle(.secondary)
            Picker("", selection: $filterWorkload) {
                Text("All").tag("all")
                ForEach(Workload.allCases) { w in Text(w.displayName).tag(w.rawValue) }
            }
            .labelsHidden().fixedSize()
            filterSeparator
            Picker("Metric", selection: $chartMetric) {
                ForEach(ChartMetric.allCases) { m in Text(m.rawValue).tag(m) }
            }
            .pickerStyle(.segmented).fixedSize()
            Spacer()
        }
        #else
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Backend.allCases) { b in
                    Toggle(b.displayName, isOn: backendBinding(b))
                        .toggleStyle(.button).font(.caption)
                }
            }
            HStack(spacing: 8) {
                Picker("", selection: $filterFlushMode) {
                    Text("All Flush").tag("all")
                    ForEach(FlushMode.allCases) { m in Text(m.displayName).tag(m.rawValue) }
                }.labelsHidden().pickerStyle(.menu)
                Picker("", selection: $filterWorkload) {
                    Text("All Workloads").tag("all")
                    ForEach(Workload.allCases) { w in Text(w.displayName).tag(w.rawValue) }
                }.labelsHidden().pickerStyle(.menu)
                Picker("Metric", selection: $chartMetric) {
                    ForEach(ChartMetric.allCases) { m in Text(m.rawValue).tag(m) }
                }.pickerStyle(.segmented)
            }
        }
        #endif
    }

    private var filterSeparator: some View {
        Divider().frame(height: 16)
    }

    // MARK: - Chart

    private struct ChartPoint: Identifiable {
        let id: String
        let backend: String
        let payloadSizeBytes: Int
        let value: Double
    }

    private var chartPoints: [ChartPoint] {
        var buckets: [String: [Double]] = [:]
        var meta:    [String: (String, Int)] = [:]
        for r in filtered {
            let key = "\(r.backend)|\(r.payloadSizeBytes)"
            buckets[key, default: []].append(chartMetric.value(for: r))
            meta[key] = (r.backend, r.payloadSizeBytes)
        }
        return buckets
            .map { key, vals in
                let (backend, size) = meta[key]!
                return ChartPoint(
                    id: key,
                    backend: backend.replacingOccurrences(of: "_", with: " ").capitalized,
                    payloadSizeBytes: size,
                    value: vals.reduce(0, +) / Double(vals.count)
                )
            }
            .sorted {
                $0.payloadSizeBytes != $1.payloadSizeBytes
                    ? $0.payloadSizeBytes < $1.payloadSizeBytes
                    : $0.backend < $1.backend
            }
    }

    @ViewBuilder private var chartSection: some View {
        if chartPoints.isEmpty {
            Text("No results match the current filters.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        } else {
            Chart(chartPoints) { pt in
                BarMark(
                    x: .value("Payload", pt.payloadSizeBytes.bytesFormatted),
                    y: .value(chartMetric.yLabel, pt.value)
                )
                .foregroundStyle(by: .value("Backend", pt.backend))
                .position(by: .value("Backend", pt.backend))
            }
            .chartXAxisLabel("Payload Size")
            .chartYAxisLabel(chartMetric.yLabel)
        }
    }

    // MARK: - Results table / list

    @ViewBuilder private var resultsTable: some View {
        #if os(macOS)
        Table(filtered) {
            TableColumn("Backend") { r in
                Text(r.backend.replacingOccurrences(of: "_", with: " ").capitalized)
            }.width(min: 80, ideal: 100)
            TableColumn("Size") { r in
                Text(r.payloadSizeBytes.bytesFormatted).monospacedDigit()
            }.width(min: 55, ideal: 65)
            TableColumn("Flush") { r in
                Text(r.flushMode)
            }.width(min: 65, ideal: 80)
            TableColumn("Trial") { r in
                Text("\(r.trial)").monospacedDigit()
            }.width(40)
            TableColumn("p50") { r in
                Text(r.p50Ns.latencyFormatted).monospacedDigit()
            }.width(min: 65, ideal: 75)
            TableColumn("p95") { r in
                Text(r.p95Ns.latencyFormatted).monospacedDigit()
            }.width(min: 65, ideal: 75)
            TableColumn("p99") { r in
                Text(r.p99Ns.latencyFormatted).monospacedDigit()
            }.width(min: 65, ideal: 75)
            TableColumn("Throughput") { r in
                Text(r.throughputBytesPerSec.throughputFormatted).monospacedDigit()
            }.width(min: 75, ideal: 90)
        }
        #else
        List(filtered) { result in
            ResultRow(result: result)
        }
        #endif
    }
}

// MARK: - Row (iOS)

private struct ResultRow: View {
    let result: BenchmarkResult

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(result.backend.replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(.headline)
                Spacer()
                Text(result.payloadSizeBytes.bytesFormatted)
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                badge(result.flushMode)
                badge("trial \(result.trial)")
                Text(result.device)
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            HStack(spacing: 18) {
                LatStat(label: "p50", ns: result.p50Ns)
                LatStat(label: "p95", ns: result.p95Ns)
                LatStat(label: "p99", ns: result.p99Ns)
                Spacer()
                Text(result.throughputBytesPerSec.throughputFormatted)
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
    }
}

private struct LatStat: View {
    let label: String
    let ns: Int64
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(ns.latencyFormatted).font(.caption.monospacedDigit())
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
