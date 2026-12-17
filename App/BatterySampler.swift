import SwiftUI
import UIKit

/// Call only while the view is active. This does not change power mode or screen settings.
@MainActor
final class BatterySampler: ObservableObject {
    @Published private(set) var observation: BatteryObservation?
    @Published private(set) var issue: ObservationStop?
    private var previousMonitoring: Bool?

    var active: Bool { previousMonitoring != nil }

    private func reading() -> BatteryReading {
        let phone = UIDevice.current
        return BatteryReading(
            uptime: SampleClock.seconds,
            level: Double(phone.batteryLevel),
            unplugged: phone.batteryState == .unplugged,
            thermal: .current
        )
    }

    func start() {
        guard !active else { return }
        observation = nil
        issue = nil
        #if targetEnvironment(simulator)
        issue = .unavailable
        #else
        let phone = UIDevice.current
        previousMonitoring = phone.isBatteryMonitoringEnabled
        phone.isBatteryMonitoringEnabled = true
        do {
            observation = try BatteryObservation(start: reading())
        } catch {
            issue = error
            restoreMonitoring()
        }
        #endif
    }

    func poll() {
        guard active, var session = observation else { return }
        session.record(reading())
        if session.stopReason != nil { restoreMonitoring() }
        observation = session
    }

    func finish(_ reason: ObservationStop = .stopped) {
        guard active, var session = observation else { return }
        let final = reading()
        if final.uptime > session.last.uptime { session.record(final) }
        session.finish(reason)
        restoreMonitoring()
        observation = session
    }

    private func restoreMonitoring() {
        guard let previousMonitoring else { return }
        UIDevice.current.isBatteryMonitoringEnabled = previousMonitoring
        self.previousMonitoring = nil
    }
}
