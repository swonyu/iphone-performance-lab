import SwiftUI
import UIKit

@main
struct PhonePerformanceLab: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                ProbeScreen()
                    .tabItem { Label("Metal", systemImage: "cpu") }
                BatteryScreen()
                    .tabItem { Label("Battery", systemImage: "battery.75percent") }
                ReportsScreen()
                    .tabItem { Label("Reports", systemImage: "chart.bar") }
            }
            .tint(.indigo)
        }
    }
}

private extension ProbeKind {
    var title: LocalizedStringKey {
        switch self {
        case .copy: "Buffer copy"
        case .matrix: "Matrix multiply"
        case .layer: "Dense layer with GELU"
        case .groups: "Threadgroup counts"
        }
    }
}

private struct ThermalRow: View {
    let level: ThermalLevel

    var label: LocalizedStringKey {
        switch level {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        case .unknown: "Unavailable"
        }
    }

    var body: some View {
        LabeledContent {
            Text(label)
        } label: {
            Label("Thermal state", systemImage: "thermometer.medium")
        }
    }
}

private struct ProbeScreen: View {
    @State private var results: [ProbeResult] = []
    @State private var reader = GPUCounterReader()
    @State private var completed = 0
    @State private var running = false
    @State private var problem: ProbeError?
    @State private var thermal = ThermalLevel.current
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ThermalRow(level: thermal)
                    Button(action: run) {
                        HStack {
                            if running { ProgressView().tint(.white) }
                            Text(running ? LocalizedStringKey("Running checks…") : "Run four checks")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("probe.run")
                    .disabled(running || !thermal.permitsWork)
                    if !thermal.permitsWork {
                        Text("Wait for thermal pressure to return to nominal or fair.")
                    } else if let problem {
                        Text(problem == .metalUnavailable ? LocalizedStringKey("Metal is unavailable on this device.") : "A check failed. No partial results are shown.")
                            .accessibilityIdentifier(problem == .metalUnavailable ? "probe.unavailable" : "probe.failed")
                    } else if !results.isEmpty {
                        Label("All four checks passed", systemImage: "checkmark.circle.fill")
                            .accessibilityIdentifier("probe.success.\(completed)")
                    }
                } header: {
                    Text("Metal checks")
                } footer: {
                    Text("The inputs are generated. CPU references verify the outputs. This small sample includes instrumentation overhead.")
                }
                ForEach(results) { result in
                    Section {
                        LabeledContent("Work items", value: result.workItems.formatted())
                        if let groups = result.verifiedGroups {
                            LabeledContent("Verified groups", value: groups.formatted())
                        }
                        metric("Submission to completion (ms)", result.timing.wallSeconds.map { $0 * 1000 })
                        metric("GPU command time (ms)", result.timing.gpuSeconds.map { $0 * 1000 })
                        if result.kind == .copy {
                            metric("Logical copy rate (GB/s)", result.logicalCopyGBPerSecond)
                        }
                    } header: {
                        Text(result.kind.title)
                    }
                }
                if !results.isEmpty {
                    Section {
                        Text("Timing covers one command per check. Group counts show completed work. Copy rate includes the payload read and write. Hardware occupancy and physical memory bandwidth are unavailable.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Performance Lab")
            .onAppear { thermal = .current }
            .onChange(of: phase) { _, _ in thermal = .current }
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
                thermal = .current
            }
        }
    }

    private func run() {
        guard !running, phase == .active else { return }
        thermal = .current
        guard thermal.permitsWork else { return }
        results = []
        problem = nil
        running = true
        Task {
            defer {
                running = false
                thermal = .current
            }
            do {
                results = try await reader.run()
                completed += 1
            } catch let issue as ProbeError {
                problem = issue
            } catch {
                problem = .commandFailed
            }
        }
    }
}

private func metric(_ label: LocalizedStringKey, _ value: Double?) -> some View {
    LabeledContent {
        if let value {
            Text(value, format: .number.precision(.significantDigits(1...5))).monospacedDigit()
        } else {
            Text("Unavailable")
        }
    } label: { Text(label) }
}

private extension ObservationStop {
    var explanation: LocalizedStringKey {
        switch self {
        case .unavailable: "The battery gauge is unavailable. Use an unplugged iPhone."
        case .connected: "Unplug the phone to observe battery use."
        case .lowBattery: "Start with more than 20% charge."
        case .heat: "Wait for thermal pressure to return to nominal or fair."
        case .levelIncreased: "The gauge rose during the interval. The last accepted sample is shown."
        case .clockChanged: "The sample clock changed. Start a new observation."
        case .expired: "The one-hour limit was reached."
        case .stopped: "Observation stopped."
        case .background: "The observation ended when this view became inactive."
        }
    }
}

private struct BatteryScreen: View {
    @StateObject private var sampler = BatterySampler()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        if sampler.active { sampler.finish() } else { sampler.start() }
                    } label: {
                        Label(sampler.active ? LocalizedStringKey("Stop observation") : "Start observation",
                              systemImage: sampler.active ? "stop.circle" : "play.circle")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("battery.toggle")
                    if let reason = sampler.issue ?? sampler.observation?.stopReason {
                        Text(reason.explanation).accessibilityIdentifier("battery.reason")
                    }
                } footer: {
                    Text("Samples every 15 seconds while this screen is active, for up to one hour. Switching tabs or leaving the app ends the observation.")
                }
                if let sample = sampler.observation {
                    Section {
                        ThermalRow(level: sample.last.thermal)
                        LabeledContent("Accepted readings", value: sample.count.formatted())
                        metric("Elapsed time (s)", sample.elapsed)
                        metric("Starting charge (%)", sample.start.level * 100)
                        metric("Last charge (%)", sample.last.level * 100)
                        metric("Drop (percentage points)", sample.percentagePointsLost)
                        metric("Estimated points per hour", sample.estimatedPointsPerHour)
                    } header: {
                        Text("Battery readings")
                    } footer: {
                        Text("The estimate needs at least ten minutes and a visible drop. The gauge covers the whole phone. It cannot isolate this app’s energy use.")
                    }
                }
            }
            .navigationTitle("Battery")
            .onDisappear { sampler.finish(.background) }
            .onChange(of: phase) { _, new in if new != .active { sampler.finish(.background) } }
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
                if sampler.active { sampler.poll() }
            }
            .task(id: sampler.active) {
                while sampler.active {
                    do { try await Task.sleep(for: .seconds(15)) } catch { return }
                    if !Task.isCancelled { sampler.poll() }
                }
            }
        }
    }
}

private struct ReportsScreen: View {
    @StateObject private var reports = BatteryDiagnosticSubscriber()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { reports.read() } label: {
                        Label("Read latest reports", systemImage: "arrow.clockwise")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("reports.refresh")
                } footer: {
                    Text("MetricKit delivers reports for this app on its own schedule. Values are kept in memory. Reports may be unavailable on Simulator.")
                }
                if let snapshot = reports.snapshot {
                    if let metrics = snapshot.metrics {
                        Section("Latest metrics") {
                            reportWindow(metrics.start, metrics.end)
                            metric("CPU time (s)", metrics.cpuSeconds)
                            metric("Peak memory (MiB)", metrics.peakMiB)
                            metric("Logical writes (MiB)", metrics.logicalWritesMiB)
                        }
                    } else {
                        Text("No metrics report yet.")
                    }
                    if let diagnostics = snapshot.diagnostics {
                        Section("Latest diagnostics") {
                            reportWindow(diagnostics.start, diagnostics.end)
                            LabeledContent("CPU exceptions", value: diagnostics.cpuExceptions.formatted())
                            LabeledContent("Disk write exceptions", value: diagnostics.diskExceptions.formatted())
                            LabeledContent("Hangs", value: diagnostics.hangs.formatted())
                            LabeledContent("Crashes", value: diagnostics.crashes.formatted())
                        }
                    } else {
                        Text("No diagnostic report yet.")
                    }
                }
            }
            .navigationTitle("Reports")
            .onDisappear { reports.stop() }
        }
    }

    private func reportWindow(_ start: Date, _ end: Date) -> some View {
        VStack(alignment: .leading) {
            LabeledContent("From", value: start.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("To", value: end.formatted(date: .abbreviated, time: .shortened))
        }
    }
}
