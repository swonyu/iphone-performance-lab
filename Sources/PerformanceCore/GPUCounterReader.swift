import Foundation
import Metal

/// Keep encoding, command completion and verification off the main actor.
public actor GPUCounterReader {
    public init() {}

    public func run() throws -> [ProbeResult] {
        try runWithLibrary { device in
            guard let library = device.makeDefaultLibrary() else { throw ProbeError.missingShader }
            return library
        }
    }

    // The macOS test target supplies the same checked-in Metal source to the local compiler.
    func runWithLibrary(_ load: @Sendable (MTLDevice) throws -> MTLLibrary) throws -> [ProbeResult] {
        guard ThermalLevel.current.permitsWork else { throw ProbeError.thermalPressure }
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw ProbeError.metalUnavailable
        }
        let library = try load(device)
        return try ProbeKind.allCases.map { kind in
            try Task.checkCancellation()
            guard ThermalLevel.current.permitsWork else { throw ProbeError.thermalPressure }
            guard let kernel = library.makeFunction(name: kind.rawValue) else { throw ProbeError.missingShader }
            let pipeline = try device.makeComputePipelineState(function: kernel)
            return try dispatch(kind: kind, pipeline: pipeline, queue: queue)
        }
    }

    private func dispatch(
        kind: ProbeKind, pipeline: MTLComputePipelineState, queue: MTLCommandQueue
    ) throws -> ProbeResult {
        let device = queue.device
        let lanes = min(64, pipeline.maxTotalThreadsPerThreadgroup, device.maxThreadsPerThreadgroup.width)
        guard lanes > 0 else { throw ProbeError.invalidDimensions }
        let work = Workload(kind, lanes: lanes)
        let groups = try ProbeWorkload.roundedThreadgroups(items: work.items, lanes: lanes)
        let inputBuffers = try work.inputs.map { input in
            try input.withUnsafeBytes { bytes -> MTLBuffer in
                guard let address = bytes.baseAddress,
                      let buffer = device.makeBuffer(bytes: address, length: bytes.count, options: .storageModeShared)
                else { throw ProbeError.allocationFailed }
                return buffer
            }
        }

        let output: MTLBuffer?
        if work.expected.isEmpty {
            output = nil
        } else {
            guard let buffer = device.makeBuffer(
                length: work.expected.count * MemoryLayout<Float>.stride, options: .storageModeShared
            ) else { throw ProbeError.allocationFailed }
            buffer.contents().initializeMemory(as: Float.self, repeating: .nan, count: work.expected.count)
            output = buffer
        }
        let counterCount = kind == .groups ? groups : 1
        guard let counters = device.makeBuffer(
            length: counterCount * MemoryLayout<UInt32>.stride, options: .storageModeShared
        ) else { throw ProbeError.allocationFailed }
        counters.contents().initializeMemory(as: UInt32.self, repeating: 0, count: counterCount)
        guard let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder() else {
            throw ProbeError.commandFailed
        }

        command.label = kind.rawValue
        encoder.setComputePipelineState(pipeline)
        // Match each shader's arguments in order. The group census takes its counter first.
        var index = 0
        func bind(_ buffer: MTLBuffer) {
            encoder.setBuffer(buffer, offset: 0, index: index)
            index += 1
        }
        for buffer in inputBuffers { bind(buffer) }
        if let output { bind(output) }
        if kind == .groups { bind(counters) }
        for dimension in work.dimensions {
            var value = UInt32(dimension)
            encoder.setBytes(&value, length: MemoryLayout<UInt32>.stride, index: index)
            index += 1
        }
        if kind != .groups { bind(counters) }
        encoder.dispatchThreadgroups(
            MTLSize(width: groups, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: lanes, height: 1, depth: 1)
        )
        encoder.endEncoding()

        let start = SampleClock.seconds
        command.commit()
        command.waitUntilCompleted()
        let end = SampleClock.seconds
        guard command.status == .completed, command.error == nil else { throw ProbeError.commandFailed }
        let timing = DispatchTiming(
            submitted: start, completed: end, gpuStart: command.gpuStartTime, gpuEnd: command.gpuEndTime
        )

        let counts = withExtendedLifetime(counters) {
            Array(UnsafeBufferPointer(
                start: counters.contents().assumingMemoryBound(to: UInt32.self), count: counterCount
            ))
        }
        try ProbeWorkload.validateCounts(counts, groups: counterCount, lanes: kind == .groups ? lanes : work.items)
        if let output {
            let values = UnsafeBufferPointer(
                start: output.contents().assumingMemoryBound(to: Float.self), count: work.expected.count
            )
            try withExtendedLifetime(output) {
                try ProbeWorkload.validateFloats(values, expected: work.expected, tolerance: kind == .layer ? 0.0001 : 0)
            }
        }
        return ProbeResult(
            kind: kind, timing: timing, workItems: counts.reduce(0) { $0 + Int($1) },
            verifiedGroups: kind == .groups ? counts.count : nil
        )
    }

    private struct Workload {
        let items: Int
        let inputs: [[Float]]
        let dimensions: [Int]
        let expected: [Float]

        init(_ kind: ProbeKind, lanes: Int) {
            typealias W = ProbeWorkload
            switch kind {
            case .copy:
                items = W.copyElements
                let src = W.values(items)
                inputs = [src]
                expected = src
                dimensions = [items]
            case .matrix:
                let a = W.values(W.rows * W.depth), b = W.values(W.depth * W.columns)
                inputs = [a, b]
                dimensions = [W.rows, W.columns, W.depth]
                expected = W.matrixReference(a, b)
                items = expected.count
            case .layer:
                let input = W.values(W.inputDim), weights = W.values(W.inputDim * W.outputDim)
                let bias = W.values(W.outputDim)
                inputs = [input, weights, bias]
                dimensions = [W.inputDim, W.outputDim]
                expected = W.layerReference(input, weights, bias)
                items = expected.count
            case .groups:
                items = W.groupCount * lanes
                inputs = []
                dimensions = [W.groupCount]
                expected = []
            }
        }
    }
}
