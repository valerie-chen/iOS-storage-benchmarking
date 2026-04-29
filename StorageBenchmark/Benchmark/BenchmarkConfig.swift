import Foundation

enum Backend: String, CaseIterable, Identifiable, Sendable {
    case coreData  = "core_data"
    case appendLog = "append_log"
    case perFile   = "per_file"
    case noOp      = "noop"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .coreData:  return "Core Data"
        case .appendLog: return "Append Log"
        case .perFile:   return "Per-File"
        case .noOp:      return "No-Op (calibration)"
        }
    }

    func makeBackend() -> any StorageBackend {
        switch self {
        case .coreData:  return CoreDataBackend()
        case .appendLog: return AppendLogBackend()
        case .perFile:   return PerFileBackend()
        case .noOp:      return NoOpBackend()
        }
    }
}

enum FlushMode: String, CaseIterable, Identifiable, Sendable {
    case `default`  = "default"
    case aggressive = "aggressive"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .default:    return "Default (OS buffered)"
        case .aggressive: return "Aggressive (F_FULLFSYNC)"
        }
    }
}

enum Workload: String, CaseIterable, Identifiable, Sendable {
    case smallWrite = "small_write"
    case largeWrite = "large_write"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .smallWrite: return "Small Writes (100 B – 1 KB)"
        case .largeWrite: return "Large Writes (1 – 50 MB)"
        }
    }

    /// Payload sizes (bytes) swept in each trial.
    var payloadSizes: [Int] {
        switch self {
        case .smallWrite: return [100, 256, 512, 1_024]
        case .largeWrite: return [1_000_000, 10_000_000, 50_000_000]
        }
    }

    /// Number of measured writes per trial (warmup not included).
    var writesPerTrial: Int {
        switch self {
        case .smallWrite: return 1_000
        case .largeWrite: return 20
        }
    }

    var trials: Int {
        switch self {
        case .smallWrite: return 5
        case .largeWrite: return 3
        }
    }
}

struct BenchmarkConfig: Sendable {
    var backend:   Backend   = .appendLog
    var flushMode: FlushMode = .default
    var workload:  Workload  = .smallWrite
}

struct SuiteConfig: Sendable {
    // noOp is excluded by default — enable explicitly for calibration runs
    var backends:   Set<Backend>   = Set(Backend.allCases.filter { $0 != .noOp })
    var flushModes: Set<FlushMode> = Set(FlushMode.allCases)
    var workloads:  Set<Workload>  = Set(Workload.allCases)
    var repetitions: Int = 1

    var combinations: [BenchmarkConfig] {
        var configs: [BenchmarkConfig] = []
        for b in Backend.allCases   where backends.contains(b) {
            for f in FlushMode.allCases where flushModes.contains(f) {
                for w in Workload.allCases  where workloads.contains(w) {
                    configs.append(BenchmarkConfig(backend: b, flushMode: f, workload: w))
                }
            }
        }
        return configs
    }

    var totalSteps: Int {
        combinations.reduce(0) { sum, c in
            sum + c.workload.payloadSizes.count * c.workload.trials
        } * max(1, repetitions)
    }
}
