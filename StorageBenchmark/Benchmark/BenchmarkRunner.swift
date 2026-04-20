import Foundation
import UIKit
import Combine

@MainActor
final class BenchmarkRunner: ObservableObject {
    @Published var isRunning = false
    @Published var progress: Double = 0
    @Published var results: [BenchmarkResult] = []
    @Published var statusMessage = ""

    private let documentsURL = FileManager.default.urls(
        for: .documentDirectory, in: .userDomainMask
    )[0]

    func run(config: BenchmarkConfig) async {
        guard !isRunning else { return }
        isRunning = true
        progress = 0

        let deviceID    = UIDevice.current.modelIdentifier
        let osVersion   = UIDevice.current.systemVersion
        let scratchBase = documentsURL.appendingPathComponent("bench_scratch")
        let resultsDir  = documentsURL.appendingPathComponent("results")

        let collected: [BenchmarkResult] = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var batch: [BenchmarkResult] = []

                let sizes      = config.workload.payloadSizes
                let numWrites  = config.workload.writesPerTrial
                let numTrials  = config.workload.trials
                // Discard first 10% of writes as warmup to reach steady-state
                let warmupN    = max(1, Int(Double(numWrites) * 0.10))
                let totalSteps = Double(sizes.count * numTrials)
                var done       = 0.0

                for payloadSize in sizes {
                    // Generate payload once per size; content doesn't affect FS-level timing.
                    let payload = Data.randomBytes(count: payloadSize)

                    for trial in 1...numTrials {
                        DispatchQueue.main.async { [weak self] in
                            self?.statusMessage =
                                "\(config.backend.displayName) · \(payloadSize.bytesFormatted) · trial \(trial)/\(numTrials)"
                        }

                        let backend = config.backend.makeBackend()
                        let runDir  = scratchBase.appendingPathComponent(UUID().uuidString)

                        if let r = executeTrial(
                            backend:   backend,
                            payload:   payload,
                            numWrites: numWrites,
                            warmupN:   warmupN,
                            flushMode: config.flushMode,
                            runDir:    runDir,
                            trial:     trial,
                            deviceID:  deviceID,
                            osVersion: osVersion,
                            workload:  config.workload
                        ) {
                            batch.append(r)
                            try? Self.saveJSON(r, to: resultsDir)
                        }

                        done += 1
                        let p = done / totalSteps
                        DispatchQueue.main.async { [weak self] in self?.progress = p }
                    }
                }

                continuation.resume(returning: batch)
            }
        }

        results.append(contentsOf: collected)
        isRunning = false
        let n = results.count
        statusMessage = "Done — \(n) result\(n == 1 ? "" : "s") saved to Documents/results/"
    }

    private static func saveJSON(_ result: BenchmarkResult, to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(result)
            .write(to: dir.appendingPathComponent("\(result.id.uuidString).json"))
    }
}

// MARK: - Trial execution (runs on a background thread)

private func executeTrial(
    backend:   any StorageBackend,
    payload:   Data,
    numWrites: Int,
    warmupN:   Int,
    flushMode: FlushMode,
    runDir:    URL,
    trial:     Int,
    deviceID:  String,
    osVersion: String,
    workload:  Workload
) -> BenchmarkResult? {
    defer { try? FileManager.default.removeItem(at: runDir) }
    do {
        try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
        try backend.setup(in: runDir)
        defer { try? backend.teardown() }

        // Warmup — not measured
        for _ in 0..<warmupN {
            try backend.write(payload, flushMode: flushMode)
        }

        // Measured writes
        var latencies = [Int64]()
        latencies.reserveCapacity(numWrites)
        let t0total = Stats.nowNs()
        for _ in 0..<numWrites {
            let t0 = Stats.nowNs()
            try backend.write(payload, flushMode: flushMode)
            latencies.append(Stats.nowNs() - t0)
        }
        let totalNs = Stats.nowNs() - t0total

        let (p50, p95, p99) = Stats.computePercentiles(latencies)
        let throughput = Double(payload.count * numWrites) / (Double(totalNs) / 1e9)

        return BenchmarkResult(
            id: UUID(),
            device: deviceID,
            osVersion: osVersion,
            timestamp: Date(),
            backend: backend.name,
            flushMode: flushMode.rawValue,
            workload: workload.rawValue,
            payloadSizeBytes: payload.count,
            numWrites: numWrites,
            trial: trial,
            latenciesNs: latencies,
            p50Ns: p50,
            p95Ns: p95,
            p99Ns: p99,
            throughputBytesPerSec: throughput
        )
    } catch {
        return nil
    }
}

// MARK: - Helpers

extension Data {
    static func randomBytes(count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes {
            _ = SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!)
        }
        return data
    }
}

extension UIDevice {
    /// Hardware model identifier, e.g. "iPhone16,2".
    var modelIdentifier: String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &machine, &size, nil, 0)
        return String(cString: machine)
    }
}

extension Int {
    var bytesFormatted: String {
        if self >= 1_000_000 { return "\(self / 1_000_000) MB" }
        if self >= 1_000     { return "\(self / 1_000) KB" }
        return "\(self) B"
    }
}
