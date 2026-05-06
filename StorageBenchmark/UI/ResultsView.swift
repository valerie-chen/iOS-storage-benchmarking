import SwiftUI
import Charts
import UniformTypeIdentifiers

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
                    ScrollView {
                        VStack(spacing: 0) {
                            chartSection
                                .padding()
                                .frame(minHeight: 260)
                            Divider()
                                .padding(.horizontal)
                            summarySection
                        }
                    }
                }
            }
        }
        .navigationTitle("Results (\(runner.results.count))")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                ShareLink(
                    item: CSVDocument(content: runner.csvString),
                    preview: SharePreview(
                        "benchmark_results.csv",
                        image: Image(systemName: "doc.plaintext")
                    )
                ) {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
                .disabled(runner.results.isEmpty)
            }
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
                    backend: Backend(rawValue: backend)?.displayName
                        ?? backend.replacingOccurrences(of: "_", with: " ").capitalized,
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

    // MARK: - Summary

    struct SummaryRow: Identifiable {
        let id: String
        let payloadSizeBytes: Int
        let p50Ns: Int64
        let p95Ns: Int64
        let p99Ns: Int64
        let throughput: Double
        let trialCount: Int
    }

    struct SummaryGroup: Identifiable {
        let id: String
        let backendLabel: String
        let flushLabel: String
        let rows: [SummaryRow]
    }

    private var summaryGroups: [SummaryGroup] {
        // Bucket by (backend, flushMode, payloadSize)
        var trialBuckets: [String: [BenchmarkResult]] = [:]
        for r in filtered {
            let key = "\(r.backend)|\(r.flushMode)|\(r.payloadSizeBytes)"
            trialBuckets[key, default: []].append(r)
        }

        // Roll up into per-(backend, flushMode) groups
        var groupRows: [String: [SummaryRow]] = [:]
        var groupMeta: [String: (String, String)] = [:]

        for (key, trials) in trialBuckets {
            let parts = key.split(separator: "|").map(String.init)
            guard parts.count == 3, let size = Int(parts[2]) else { continue }
            let backend = parts[0], flush = parts[1]
            let groupKey = "\(backend)|\(flush)"

            let avg = { (vals: [Double]) -> Double in vals.reduce(0, +) / Double(vals.count) }
            let row = SummaryRow(
                id: key,
                payloadSizeBytes: size,
                p50Ns: Int64(avg(trials.map { Double($0.p50Ns) })),
                p95Ns: Int64(avg(trials.map { Double($0.p95Ns) })),
                p99Ns: Int64(avg(trials.map { Double($0.p99Ns) })),
                throughput: avg(trials.map { $0.throughputBytesPerSec }),
                trialCount: trials.count
            )
            groupRows[groupKey, default: []].append(row)
            groupMeta[groupKey] = (
                Backend(rawValue: backend)?.displayName
                    ?? backend.replacingOccurrences(of: "_", with: " ").capitalized,
                FlushMode(rawValue: flush)?.displayName ?? flush
            )
        }

        return groupRows
            .map { key, rows in
                let (backendLabel, flushLabel) = groupMeta[key]!
                return SummaryGroup(
                    id: key,
                    backendLabel: backendLabel,
                    flushLabel: flushLabel,
                    rows: rows.sorted { $0.payloadSizeBytes < $1.payloadSizeBytes }
                )
            }
            .sorted { $0.id < $1.id }
    }

    @ViewBuilder private var summarySection: some View {
        if summaryGroups.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(summaryGroups) { group in
                    SummaryCard(group: group)
                }
            }
            .padding()
        }
    }
}

// MARK: - Summary card

private struct SummaryCard: View {
    let group: ResultsView.SummaryGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(group.backendLabel)  ·  \(group.flushLabel)")
                .font(.subheadline.bold())

            VStack(spacing: 4) {
                // Column headers
                HStack {
                    Text("Size")   .frame(width: 60, alignment: .leading)
                    Text("p50")    .frame(width: 72, alignment: .trailing)
                    Text("p95")    .frame(width: 72, alignment: .trailing)
                    Text("p99")    .frame(width: 72, alignment: .trailing)
                    Spacer()
                    Text("Throughput").frame(width: 90, alignment: .trailing)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Divider()

                ForEach(group.rows) { row in
                    HStack {
                        Text(row.payloadSizeBytes.bytesFormatted)
                            .frame(width: 60, alignment: .leading)
                        Text(row.p50Ns.latencyFormatted)
                            .frame(width: 72, alignment: .trailing)
                        Text(row.p95Ns.latencyFormatted)
                            .frame(width: 72, alignment: .trailing)
                        Text(row.p99Ns.latencyFormatted)
                            .frame(width: 72, alignment: .trailing)
                        Spacer()
                        Text(row.throughput.throughputFormatted)
                            .frame(width: 90, alignment: .trailing)
                    }
                    .font(.caption.monospacedDigit())
                }
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - CSV export

struct CSVDocument: Transferable {
    let content: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { doc in
            doc.content.data(using: .utf8) ?? Data()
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
