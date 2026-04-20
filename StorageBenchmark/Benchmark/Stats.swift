import Foundation

enum Stats {
    /// Nanoseconds from CLOCK_MONOTONIC_RAW — immune to wall-clock adjustments, lower
    /// overhead than Date(). Use this for all benchmark timing.
    static func nowNs() -> Int64 {
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
        return Int64(ts.tv_sec) * 1_000_000_000 + Int64(ts.tv_nsec)
    }

    /// Returns (p50, p95, p99) in nanoseconds from an unsorted latency array.
    static func computePercentiles(_ latencies: [Int64]) -> (p50: Int64, p95: Int64, p99: Int64) {
        guard !latencies.isEmpty else { return (0, 0, 0) }
        let sorted = latencies.sorted()
        return (
            percentile(sorted, 0.50),
            percentile(sorted, 0.95),
            percentile(sorted, 0.99)
        )
    }

    private static func percentile(_ sorted: [Int64], _ p: Double) -> Int64 {
        let idx = Int((Double(sorted.count - 1) * p).rounded())
        return sorted[idx]
    }
}
