import Foundation

/// One reading from the iPhone's motion sensor, reduced to what we need.
struct MotionSample {
    enum Kind { case driving, onFoot, still, other }
    let date: Date
    let kind: Kind
}

/// Decides when a drive has ended in parking. It has no iPhone code in it, so it can be tested anywhere.
struct ParkingDetector {
    /// Ignore "drives" shorter than this; they are usually sensor mistakes.
    static let shortestDrive: TimeInterval = 60
    /// Sitting still this long after driving counts as parked, even without getting out.
    static let stillMeansParked: TimeInterval = 4 * 60
    /// If the sensor keeps saying "driving" but the car has not moved for this long, it is parked.
    static let notMovingMeansParked: TimeInterval = 10 * 60

    private var driveStart: Date?
    private var stillSince: Date?
    private var lastMoved: Date?

    var isDriving: Bool { driveStart != nil }

    /// Feed in a motion reading. Returns the time of parking if this reading shows you have parked.
    mutating func add(_ sample: MotionSample) -> Date? {
        let parkedEarlier = check(at: sample.date)

        switch sample.kind {
        case .driving:
            if driveStart == nil { driveStart = sample.date }
            stillSince = nil
        case .onFoot:
            if let start = driveStart {
                let longEnough = sample.date.timeIntervalSince(start) >= Self.shortestDrive
                reset()
                if longEnough { return sample.date }
            }
        case .still:
            if driveStart != nil && stillSince == nil { stillSince = sample.date }
        case .other:
            break
        }
        return parkedEarlier
    }

    /// Feed in the speed from GPS, in metres per second. Negative means unknown.
    mutating func addSpeed(_ speed: Double, at date: Date) {
        guard isDriving else { return }
        if speed > 3 {
            lastMoved = date
            stillSince = nil
        } else if lastMoved == nil {
            lastMoved = date
        }
    }

    /// Call regularly while driving. Returns the time of parking once the car has been still long enough.
    mutating func check(at now: Date) -> Date? {
        guard let start = driveStart else { return nil }
        var parkedAt: Date?
        if let since = stillSince, now.timeIntervalSince(since) >= Self.stillMeansParked {
            parkedAt = since
        } else if let moved = lastMoved, now.timeIntervalSince(moved) >= Self.notMovingMeansParked {
            parkedAt = moved
        }
        guard let parkedAt else { return nil }
        reset()
        return parkedAt.timeIntervalSince(start) >= Self.shortestDrive ? parkedAt : nil
    }

    private mutating func reset() {
        driveStart = nil
        stillSince = nil
        lastMoved = nil
    }

    /// Goes through past readings, for when iOS wakes the app after the fact.
    /// `parkedAt` is nil if you have not parked, or have since driven off again.
    static func replay(_ samples: [MotionSample], now: Date) -> (detector: ParkingDetector, parkedAt: Date?) {
        var detector = ParkingDetector()
        var parkedAt: Date?
        for sample in samples {
            if let date = detector.add(sample) { parkedAt = date }
        }
        if let date = detector.check(at: now) { parkedAt = date }
        return (detector, detector.isDriving ? nil : parkedAt)
    }
}
