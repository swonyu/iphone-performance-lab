import Foundation
import Metal
import XCTest
@testable import PerformanceCore

@MainActor
final class MetalIntegrationTests: XCTestCase {
    func testEveryKernelAgainstReferenceValues() async throws {
        try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "Metal is unavailable.")
        try XCTSkipUnless(ThermalLevel.current.permitsWork, "The system has elevated thermal pressure.")
        let reader = GPUCounterReader()
        #if os(macOS)
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Shaders/GPUCounterInstrumentation.metal")
        let text = try String(contentsOf: source, encoding: .utf8)
        let results = try await reader.runWithLibrary { try $0.makeLibrary(source: text, options: nil) }
        #else
        let results = try await reader.run()
        #endif
        XCTAssertEqual(results.map(\.kind), [.copy, .matrix, .layer, .groups])
        XCTAssertEqual(results.prefix(3).map(\.workItems), [65_539, 391, 49])
        XCTAssertEqual(results.last?.verifiedGroups, 4)
        XCTAssertTrue(results.allSatisfy { $0.workItems > 0 })
    }
}
