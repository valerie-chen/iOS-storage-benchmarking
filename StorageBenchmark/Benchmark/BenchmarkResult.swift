import Foundation

struct BenchmarkResult: Codable, Identifiable, Sendable {
    let id: UUID
    let device: String
    let osVersion: String
    let timestamp: Date
    let backend: String        // "core_data" | "append_log" | "per_file"
    let flushMode: String      // "default" | "aggressive"
    let workload: String       // "small_write" | "large_write"
    let payloadSizeBytes: Int
    let numWrites: Int
    let trial: Int
    let latenciesNs: [Int64]   // per-write nanosecond times (measured writes only, warmup excluded)
    let p50Ns: Int64
    let p95Ns: Int64
    let p99Ns: Int64
    let throughputBytesPerSec: Double
    // Wall time for the entire measured phase (warmup excluded). Nil for results from older builds.
    let totalTrialNs: Int64?
}
