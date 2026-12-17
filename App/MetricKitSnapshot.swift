import Foundation
import Combine
import MetricKit

/// Convert each available report into display values. Never retain a raw payload or a stack trace.
struct MetricKitSnapshot: Sendable {
    struct Metrics: Sendable {
        let start: Date
        let end: Date
        let cpuSeconds: Double?
        let peakMiB: Double?
        let logicalWritesMiB: Double?

        init(_ payload: MXMetricPayload) {
            start = payload.timeStampBegin
            end = payload.timeStampEnd
            cpuSeconds = payload.cpuMetrics?.cumulativeCPUTime.converted(to: .seconds).value
            peakMiB = payload.memoryMetrics?.peakMemoryUsage.converted(to: .mebibytes).value
            logicalWritesMiB = payload.diskIOMetrics?.cumulativeLogicalWrites.converted(to: .mebibytes).value
        }
    }

    struct Diagnostics: Sendable {
        let start: Date
        let end: Date
        let cpuExceptions: Int
        let diskExceptions: Int
        let hangs: Int
        let crashes: Int

        init(_ payload: MXDiagnosticPayload) {
            start = payload.timeStampBegin
            end = payload.timeStampEnd
            cpuExceptions = payload.cpuExceptionDiagnostics?.count ?? 0
            diskExceptions = payload.diskWriteExceptionDiagnostics?.count ?? 0
            hangs = payload.hangDiagnostics?.count ?? 0
            crashes = payload.crashDiagnostics?.count ?? 0
        }
    }

    var metrics: Metrics?
    var diagnostics: Diagnostics?
}

/// Registration is scoped to the Reports view and starts only after an explicit request.
@MainActor
final class BatteryDiagnosticSubscriber: NSObject, ObservableObject, MXMetricManagerSubscriber {
    @Published private(set) var snapshot: MetricKitSnapshot?
    private var subscribed = false

    func read() {
        let manager = MXMetricManager.shared
        if !subscribed {
            subscribed = true
            manager.add(self)
        }
        if snapshot == nil { snapshot = MetricKitSnapshot() }
        didReceive(manager.pastPayloads)
        didReceive(manager.pastDiagnosticPayloads)
    }

    func stop() {
        guard subscribed else { return }
        subscribed = false
        MXMetricManager.shared.remove(self)
    }

    nonisolated func didReceive(_ payloads: [MXMetricPayload]) {
        guard let latest = payloads.max(by: { $0.timeStampEnd < $1.timeStampEnd }) else { return }
        let result = MetricKitSnapshot.Metrics(latest)
        Task { @MainActor [weak self] in
            guard let self, subscribed, result.end >= (snapshot?.metrics?.end ?? .distantPast) else { return }
            snapshot?.metrics = result
        }
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard let latest = payloads.max(by: { $0.timeStampEnd < $1.timeStampEnd }) else { return }
        let result = MetricKitSnapshot.Diagnostics(latest)
        Task { @MainActor [weak self] in
            guard let self, subscribed, result.end >= (snapshot?.diagnostics?.end ?? .distantPast) else { return }
            snapshot?.diagnostics = result
        }
    }
}
