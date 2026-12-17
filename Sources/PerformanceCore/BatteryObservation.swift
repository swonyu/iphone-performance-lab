import Foundation

/// A reading of system thermal pressure. It cannot identify the cause of slow frames.
public enum ThermalLevel: Equatable, Sendable {
    case nominal, fair, serious, critical, unknown

    public var permitsWork: Bool {
        self == .nominal || self == .fair
    }

    public static var current: Self {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .unknown
        }
    }
}

/// Use monotonic time and a battery level in 0...1. Unknown readings end the interval.
public struct BatteryReading: Sendable {
    public let uptime: TimeInterval
    public let level: Double
    public let unplugged: Bool
    public let thermal: ThermalLevel

    public init(uptime: TimeInterval, level: Double, unplugged: Bool, thermal: ThermalLevel) {
        self.uptime = uptime
        self.level = level
        self.unplugged = unplugged
        self.thermal = thermal
    }
}

public enum ObservationStop: Error, Equatable, Sendable {
    case unavailable, connected, lowBattery, heat, clockChanged, levelIncreased, expired, stopped, background
}

/// Only accepted readings contribute to the observation. A rejected sample never changes the endpoints.
public struct BatteryObservation: Sendable {
    public static let minimumRateInterval: TimeInterval = 600
    public static let maximumDuration: TimeInterval = 3600

    public let start: BatteryReading
    public private(set) var last: BatteryReading
    public private(set) var count = 1
    public private(set) var stopReason: ObservationStop?

    public init(start: BatteryReading) throws(ObservationStop) {
        try Self.validate(start)
        self.start = start
        self.last = start
    }

    public var elapsed: TimeInterval { last.uptime - start.uptime }
    public var percentagePointsLost: Double { (start.level - last.level) * 100 }

    /// A coarse extrapolation. A flat battery gauge cannot establish a zero drain rate.
    public var estimatedPointsPerHour: Double? {
        guard elapsed >= Self.minimumRateInterval, percentagePointsLost > 0 else { return nil }
        return percentagePointsLost * 3600 / elapsed
    }

    public mutating func record(_ sample: BatteryReading) {
        guard stopReason == nil else { return }
        do { try Self.validate(sample) }
        catch { stopReason = error; return }
        guard sample.uptime > last.uptime else { stopReason = .clockChanged; return }
        guard sample.level <= last.level else { stopReason = .levelIncreased; return }
        guard sample.uptime - start.uptime <= Self.maximumDuration else { stopReason = .expired; return }
        last = sample
        count += 1
        if elapsed == Self.maximumDuration { stopReason = .expired }
    }

    public mutating func finish(_ reason: ObservationStop = .stopped) {
        if stopReason == nil { stopReason = reason }
    }

    private static func validate(_ sample: BatteryReading) throws(ObservationStop) {
        guard sample.uptime.isFinite, sample.uptime >= 0 else { throw .clockChanged }
        guard (0...1).contains(sample.level) else { throw .unavailable }
        guard sample.unplugged else { throw .connected }
        // UIDevice supplies a Float. Its 20% reading widens to a value just above Double(0.20).
        guard sample.level > Double(Float(0.20)) else { throw .lowBattery }
        guard sample.thermal.permitsWork else { throw .heat }
    }
}
