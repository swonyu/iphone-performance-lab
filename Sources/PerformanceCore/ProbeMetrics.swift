import Foundation

/// Seconds since the first reading in this process. No boot timestamp or wall-clock value is needed.
enum SampleClock {
    private static let epoch = ContinuousClock.now

    static var seconds: TimeInterval {
        let interval = epoch.duration(to: .now).components
        return Double(interval.seconds) + Double(interval.attoseconds) / 1e18
    }
}

public enum ProbeKind: String, CaseIterable, Sendable {
    case copy = "bandwidth_probe"
    case matrix = "instrumented_matmul"
    case layer = "instrumented_ffn_layer"
    case groups = "threadgroup_probe"
}

public struct DispatchTiming: Equatable, Sendable {
    public let wallSeconds: Double?
    public let gpuSeconds: Double?

    public init(submitted: TimeInterval, completed: TimeInterval, gpuStart: TimeInterval, gpuEnd: TimeInterval) {
        wallSeconds = Self.duration(start: submitted, end: completed)
        gpuSeconds = gpuStart > 0 ? Self.duration(start: gpuStart, end: gpuEnd) : nil
    }

    private static func duration(start: Double, end: Double) -> Double? {
        guard start >= 0, end > start, start.isFinite, end.isFinite else { return nil }
        return end - start
    }

    /// Copy payload only. Does not include atomics or any estimate of cache traffic.
    public func logicalCopyGBPerSecond(elements: Int) -> Double? {
        guard (1...ProbeWorkload.maxCopyElements).contains(elements), let gpuSeconds else { return nil }
        let bytes = Double(elements) * Double(MemoryLayout<Float>.stride) * 2
        let result = bytes / gpuSeconds / 1_000_000_000
        return result.isFinite ? result : nil
    }
}

public struct ProbeResult: Sendable, Identifiable {
    public var id: ProbeKind { kind }
    public let kind: ProbeKind
    public let timing: DispatchTiming
    /// Valid invocations counted in the shader, excluding padding lanes.
    public let workItems: Int
    /// Groups that completed all requested lanes, not simultaneous hardware occupancy.
    public let verifiedGroups: Int?

    public var logicalCopyGBPerSecond: Double? {
        kind == .copy ? timing.logicalCopyGBPerSecond(elements: workItems) : nil
    }
}

public enum ProbeError: Error, Equatable, Sendable {
    case metalUnavailable, missingShader, invalidDimensions, allocationFailed
    case commandFailed, inconsistentCount, incorrectOutput, thermalPressure
}

enum ProbeWorkload {
    static let maxCopyElements = 1_048_576
    static let copyElements = 65_539
    static let rows = 17, columns = 23, depth = 16
    static let inputDim = 32, outputDim = 49
    static let groupCount = 4

    static func roundedThreadgroups(items: Int, lanes: Int) throws -> Int {
        guard (1...maxCopyElements).contains(items), (1...1024).contains(lanes) else {
            throw ProbeError.invalidDimensions
        }
        return (items + lanes - 1) / lanes
    }

    static func values(_ count: Int) -> [Float] {
        (0..<count).map { Float(($0 * 17 + 5) % 31 - 15) / 16 }
    }

    static func matrixReference(_ a: [Float], _ b: [Float]) -> [Float] {
        var result = [Float](repeating: 0, count: rows * columns)
        for row in 0..<rows {
            for column in 0..<columns {
                for k in 0..<depth {
                    result[row * columns + column] += a[row * depth + k] * b[k * columns + column]
                }
            }
        }
        return result
    }

    static func layerReference(_ input: [Float], _ weights: [Float], _ bias: [Float]) -> [Float] {
        (0..<outputDim).map { index in
            var x = bias[index]
            for i in 0..<inputDim { x += input[i] * weights[index * inputDim + i] }
            let argument = Float(0.7978845608) * (x + Float(0.044715) * x * x * x)
            return x * 0.5 * (1 + tanh(argument))
        }
    }

    static func validateCounts(_ counts: [UInt32], groups: Int, lanes: Int) throws {
        guard groups > 0, groups <= groupCount, lanes > 0, lanes <= maxCopyElements,
              counts.count == groups, counts.allSatisfy({ Int($0) == lanes }) else {
            throw ProbeError.inconsistentCount
        }
    }

    static func validateFloats(_ actual: UnsafeBufferPointer<Float>, expected: [Float], tolerance: Float) throws {
        guard !expected.isEmpty, actual.count == expected.count else { throw ProbeError.incorrectOutput }
        for i in actual.indices {
            guard actual[i].isFinite, abs(actual[i] - expected[i]) <= tolerance else {
                throw ProbeError.incorrectOutput
            }
        }
    }
}
