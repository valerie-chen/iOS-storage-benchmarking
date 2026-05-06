import SwiftUI
import Charts

// MARK: - Chart type

enum AnalyticsChart: String, CaseIterable, Identifiable {
    case cdf        = "Latency CDF"
    case tail       = "Tail Latency"
    case throughput = "Throughput"
    var id: String { rawValue }
}

// MARK: - Main view

struct AnalyticsView: View {
    @ObservedObject var runner: BenchmarkRunner

    @State private var selectedChart: AnalyticsChart = .cdf
    @State private var selectedSize: Int = 256

    var body: some View {
        Group {
            if runner.results.isEmpty {
                ContentUnavailableView(
                    "No Results Yet",
                    systemImage: "waveform.path.ecg",
                    description: Text("Run benchmarks from the Run tab.")
                )
            } else {
                mainBody
            }
        }
        .navigationTitle("Analytics")
        .onAppear { autoSelectSize() }
        .onChange(of: runner.results.count) { _, _ in autoSelectSize() }
    }

    private func autoSelectSize() {
        if !availableSizes.contains(selectedSize) {
            selectedSize = availableSizes.first ?? 256
        }
    }

    private var availableSizes: [Int] {
        Array(Set(analyticsResults.map(\.payloadSizeBytes))).sorted()
    }

    private var deviceInfo: String {
        guard let r = runner.results.first else { return "" }
        return "\(r.device) · \(r.osVersion)"
    }

    // MARK: - Layout

    @ViewBuilder private var mainBody: some View {
        VStack(spacing: 0) {
            Picker("Chart", selection: $selectedChart) {
                ForEach(AnalyticsChart.allCases) { c in Text(c.rawValue).tag(c) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.vertical, 10)
            .background(.bar)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if selectedChart != .throughput {
                        sizePicker
                    }
                    Text(chartTitle)
                        .font(.headline)
                    chartBody
                    let tw = takeaway
                    if !tw.isEmpty {
                        Text(tw)
                            .italic()
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
        }
    }

    @ViewBuilder private var sizePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Payload Size").font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(availableSizes, id: \.self) { size in
                        Button(size.bytesFormatted) { selectedSize = size }
                            .buttonStyle(.bordered)
                            .tint(size == selectedSize ? .accentColor : nil)
                            .fontWeight(size == selectedSize ? .semibold : .regular)
                    }
                }
            }
        }
    }

    private var chartTitle: String {
        switch selectedChart {
        case .cdf:
            return "Write Latency CDF — \(selectedSize.bytesFormatted) · \(deviceInfo)"
        case .tail:
            return "Tail Latency (p50/p95/p99) — \(selectedSize.bytesFormatted) · \(deviceInfo)"
        case .throughput:
            return "Write Throughput — \(deviceInfo)"
        }
    }

    @ViewBuilder private var chartBody: some View {
        switch selectedChart {
        case .cdf:        cdfChart
        case .tail:       tailChart
        case .throughput: throughputChart
        }
    }

    private var takeaway: String {
        switch selectedChart {
        case .cdf:        cdfTakeaway
        case .tail:       tailTakeaway
        case .throughput: throughputTakeaway
        }
    }

    // MARK: - Shared color palette

    func backendColor(_ rawBackend: String) -> Color {
        switch rawBackend {
        case "core_data":  return .blue
        case "append_log": return .green
        case "per_file":   return .orange
        case "noop":       return .gray
        default:           return .purple
        }
    }

    func configLabel(_ backend: String, _ flush: String) -> String {
        let b = Backend(rawValue: backend)?.displayName ?? backend
        let f = flush == "aggressive" ? "Aggressive" : "Default"
        return "\(b) – \(f)"
    }

    private var analyticsResults: [BenchmarkResult] {
        runner.results.filter { $0.backend != Backend.noOp.rawValue }
    }

    private var uniqueBackendDisplayNames: [String] {
        let names = Set(analyticsResults.map {
            Backend(rawValue: $0.backend)?.displayName ?? $0.backend
        })
        return names.sorted()
    }

    private func rawBackend(for displayName: String) -> String {
        Backend.allCases.first { $0.displayName == displayName }?.rawValue ?? "noop"
    }
}

// MARK: - Chart A: Latency CDF

private struct CDFPoint: Identifiable {
    let id = UUID()
    let latencyUs: Double
    let cdf: Double
    let configLabel: String
    let backendDisplay: String
    let isAggressive: Bool
}

extension AnalyticsView {
    private var cdfData: [CDFPoint] {
        let keys = Set(analyticsResults.map { "\($0.backend)|\($0.flushMode)" })
        return keys.flatMap { key -> [CDFPoint] in
            let parts = key.split(separator: "|").map(String.init)
            guard parts.count == 2 else { return [] }
            let backend = parts[0], flush = parts[1]
            let relevant = analyticsResults.filter {
                $0.backend == backend && $0.flushMode == flush && $0.payloadSizeBytes == selectedSize
            }
            guard !relevant.isEmpty else { return [] }
            // Filter out zero/negative values — log(0) is undefined and crashes the chart renderer.
            let all = relevant.flatMap { $0.latenciesNs }
                              .compactMap { $0 > 0 ? Double($0) / 1_000 : nil }
                              .sorted()
            let n = all.count
            let step = max(1, n / 300)
            var pts = [CDFPoint]()
            var i = 0
            while i < n {
                pts.append(CDFPoint(
                    latencyUs: all[i], cdf: Double(i + 1) / Double(n),
                    configLabel: configLabel(backend, flush),
                    backendDisplay: Backend(rawValue: backend)?.displayName ?? backend,
                    isAggressive: flush == "aggressive"
                ))
                i += step
            }
            if pts.last?.cdf != 1.0, let last = all.last {
                pts.append(CDFPoint(
                    latencyUs: last, cdf: 1.0,
                    configLabel: configLabel(backend, flush),
                    backendDisplay: Backend(rawValue: backend)?.displayName ?? backend,
                    isAggressive: flush == "aggressive"
                ))
            }
            return pts
        }
    }

    @ViewBuilder var cdfChart: some View {
        let pts = cdfData
        if pts.isEmpty {
            Text("No data for \(selectedSize.bytesFormatted). Run a benchmark with this payload size.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity)
        } else {
            Chart(pts) { pt in
                LineMark(
                    x: .value("Latency (µs)", pt.latencyUs),
                    y: .value("CDF", pt.cdf),
                    series: .value("Config", pt.configLabel)
                )
                .foregroundStyle(by: .value("Backend", pt.backendDisplay))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: pt.isAggressive ? [6, 3] : []))
            }
            .chartXScale(type: .log)
            .chartXAxisLabel("Latency (µs) — log scale", alignment: .center)
            .chartYAxisLabel("Cumulative fraction", alignment: .center)
            .chartForegroundStyleScale(
                domain: uniqueBackendDisplayNames,
                range: uniqueBackendDisplayNames.map { backendColor(rawBackend(for: $0)) }
            )
            .chartYAxis {
                AxisMarks(values: [0.0, 0.25, 0.5, 0.75, 0.9, 0.99, 1.0]) { v in
                    AxisGridLine()
                    AxisTick()
                    if let d = v.as(Double.self) {
                        AxisValueLabel(
                            d == 0.99 ? "p99" : d == 0.9 ? "p90" : d == 0.5 ? "p50" : "\(Int(d * 100))%"
                        )
                    }
                }
            }
            .frame(height: 320)
        }
    }

    var cdfTakeaway: String {
        let relevant = analyticsResults.filter { $0.payloadSizeBytes == selectedSize }
        guard !relevant.isEmpty else { return "" }
        let byKey = Dictionary(grouping: relevant) { "\($0.backend)|\($0.flushMode)" }
        let medians = byKey.compactMapValues { trials -> Int64? in
            let sorted = trials.map(\.p50Ns).sorted()
            return sorted.isEmpty ? nil : sorted[sorted.count / 2]
        }
        guard let fastest = medians.min(by: { $0.value < $1.value }),
              let slowest = medians.max(by: { $0.value < $1.value }),
              fastest.value > 0 else { return "" }
        let ratio = Int(Double(slowest.value) / Double(fastest.value))
        let fp = fastest.key.split(separator: "|").map(String.init)
        let sp = slowest.key.split(separator: "|").map(String.init)
        guard fp.count == 2, sp.count == 2 else { return "" }
        return "\(configLabel(fp[0], fp[1])) is ~\(ratio)× faster at p50 than \(configLabel(sp[0], sp[1]))"
    }
}

// MARK: - Chart B: Tail Latency

private struct TailBar: Identifiable {
    let id = UUID()
    let configLabel: String
    let percentile: String
    let latencyUs: Double
}

extension AnalyticsView {
    private var tailData: [TailBar] {
        let byKey = Dictionary(
            grouping: analyticsResults.filter { $0.payloadSizeBytes == selectedSize },
            by: { "\($0.backend)|\($0.flushMode)" }
        )
        return byKey.flatMap { key, trials -> [TailBar] in
            let parts = key.split(separator: "|").map(String.init)
            guard parts.count == 2 else { return [] }
            let label = configLabel(parts[0], parts[1])
            func avg(_ vals: [Int64]) -> Double { Double(vals.reduce(0, +)) / Double(vals.count) / 1_000 }
            return [
                TailBar(configLabel: label, percentile: "p50", latencyUs: avg(trials.map(\.p50Ns))),
                TailBar(configLabel: label, percentile: "p95", latencyUs: avg(trials.map(\.p95Ns))),
                TailBar(configLabel: label, percentile: "p99", latencyUs: avg(trials.map(\.p99Ns))),
            ]
        }
        .sorted { $0.configLabel == $1.configLabel ? $0.percentile < $1.percentile : $0.configLabel < $1.configLabel }
    }

    @ViewBuilder var tailChart: some View {
        let bars = tailData
        if bars.isEmpty {
            Text("No data for \(selectedSize.bytesFormatted). Run a benchmark with this payload size.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity)
        } else {
            Chart(bars) { bar in
                BarMark(
                    x: .value("Latency (µs)", bar.latencyUs),
                    y: .value("Configuration", bar.configLabel)
                )
                .foregroundStyle(by: .value("Percentile", bar.percentile))
                .position(by: .value("Percentile", bar.percentile))
            }
            .chartXAxisLabel("Latency (µs)", alignment: .center)
            .chartForegroundStyleScale(
                domain: ["p50", "p95", "p99"],
                range: [Color.teal, Color.indigo, Color.pink]
            )
            .frame(height: 340)
        }
    }

    var tailTakeaway: String {
        let bars = tailData.filter { $0.percentile == "p99" }
        guard let hi = bars.max(by: { $0.latencyUs < $1.latencyUs }),
              let lo = bars.min(by: { $0.latencyUs < $1.latencyUs }),
              lo.latencyUs > 0 else { return "" }
        let ratio = Int(hi.latencyUs / lo.latencyUs)
        return "\(hi.configLabel) p99 is \(ratio)× higher than \(lo.configLabel)"
    }
}

// MARK: - Chart C: Throughput

private struct ThroughputPoint: Identifiable {
    let id = UUID()
    let configLabel: String
    let backendDisplay: String
    let isAggressive: Bool
    let payloadMB: Double
    let throughputMBs: Double
}

extension AnalyticsView {
    private var throughputData: [ThroughputPoint] {
        let byKey = Dictionary(
            grouping: analyticsResults,
            by: { "\($0.backend)|\($0.flushMode)|\($0.payloadSizeBytes)" }
        )
        return byKey.compactMap { key, trials -> ThroughputPoint? in
            let parts = key.split(separator: "|").map(String.init)
            guard parts.count == 3, let sizeBytes = Int(parts[2]) else { return nil }
            let backend = parts[0], flush = parts[1]
            let avgTP = trials.map(\.throughputBytesPerSec).reduce(0, +) / Double(trials.count)
            return ThroughputPoint(
                configLabel: configLabel(backend, flush),
                backendDisplay: Backend(rawValue: backend)?.displayName ?? backend,
                isAggressive: flush == "aggressive",
                payloadMB: Double(sizeBytes) / 1_000_000,
                throughputMBs: avgTP / 1_000_000
            )
        }
        .sorted { $0.payloadMB < $1.payloadMB }
    }

    @ViewBuilder var throughputChart: some View {
        let pts = throughputData
        if pts.isEmpty {
            Text("No results found. Run a benchmark first.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity)
        } else {
            Chart(pts) { pt in
                LineMark(
                    x: .value("Payload (MB)", pt.payloadMB),
                    y: .value("Throughput (MB/s)", pt.throughputMBs),
                    series: .value("Config", pt.configLabel)
                )
                .foregroundStyle(by: .value("Backend", pt.backendDisplay))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: pt.isAggressive ? [6, 3] : []))
                PointMark(
                    x: .value("Payload (MB)", pt.payloadMB),
                    y: .value("Throughput (MB/s)", pt.throughputMBs)
                )
                .foregroundStyle(by: .value("Backend", pt.backendDisplay))
                .symbolSize(40)
            }
            .chartXScale(type: .log)
            .chartXAxisLabel("Payload size (MB) — log scale", alignment: .center)
            .chartYAxisLabel("Throughput (MB/s)", alignment: .center)
            .chartForegroundStyleScale(
                domain: uniqueBackendDisplayNames,
                range: uniqueBackendDisplayNames.map { backendColor(rawBackend(for: $0)) }
            )
            .frame(height: 320)
        }
    }

    var throughputTakeaway: String {
        guard let best = throughputData.max(by: { $0.throughputMBs < $1.throughputMBs }) else { return "" }
        let sizeLabel = best.payloadMB >= 1 ? "\(Int(best.payloadMB)) MB" : "\(Int(best.payloadMB * 1000)) KB"
        return "Peak: \(best.configLabel) at \(sizeLabel) — \(String(format: "%.1f MB/s", best.throughputMBs))"
    }
}
