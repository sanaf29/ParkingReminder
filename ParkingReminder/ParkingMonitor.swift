import Combine
import CoreLocation
import CoreMotion
import UIKit

/// Watches for the end of a drive, then asks Google Maps about parking nearby and sends the reminder.
///
/// To save battery it sleeps until iOS reports that you have moved a few hundred metres, or have arrived at
/// or left a place. It then follows the drive with GPS and the motion sensor until you park.
@MainActor
final class ParkingMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = ParkingMonitor()

    @Published private(set) var problems: [String] = []

    /// How far back to look when iOS wakes the app late.
    private static let lookBack: TimeInterval = 45 * 60
    /// Too late to be useful after this.
    private static let latestReminder: TimeInterval = 30 * 60
    /// After a wake-up, wait this long for the motion sensor to notice driving.
    private static let waitForDriving: TimeInterval = 5 * 60

    private let store = Store.shared
    private let location = CLLocationManager()
    private let motion = CMMotionActivityManager()
    private var detector = ParkingDetector()
    private var isTracking = false
    private var isCheckingHistory = false
    private var trackingStarted = Date.distantPast
    private var locationWaiters: [CheckedContinuation<CLLocation?, Never>] = []

    override private init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        location.activityType = .automotiveNavigation
        location.pausesLocationUpdatesAutomatically = false
    }

    // MARK: On and off

    func turnOn() async {
        store.isOn = true
        store.handledUntil = Date()
        await Reminder.shared.askPermission()
        _ = await motionHistory(since: Date().addingTimeInterval(-60)) // makes iOS ask for motion access
        if location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization() // "Always" is requested once this is answered
        } else {
            location.requestAlwaysAuthorization()
        }
        startWaiting()
        await refreshProblems()
    }

    func turnOff() {
        store.isOn = false
        location.stopMonitoringSignificantLocationChanges()
        location.stopMonitoringVisits()
        stopTracking()
        Reminder.shared.clear()
    }

    /// Call at every launch. iOS also launches the app in the background after you move.
    func startWaiting() {
        guard store.isOn else { return }
        location.startMonitoringSignificantLocationChanges()
        location.startMonitoringVisits()
    }

    func refreshProblems() async {
        var found: [String] = []
        if store.isOn {
            if location.authorizationStatus != .authorizedAlways {
                found.append("Location must be set to Always, or the app can't notice you parking.")
            } else if location.accuracyAuthorization != .fullAccuracy {
                found.append("Turn on Precise Location so Google Maps can find the right parking lot.")
            }
            if CMMotionActivityManager.authorizationStatus() != .authorized {
                found.append("Motion & Fitness must be on, or the app can't tell driving from walking.")
            }
            if await !Reminder.shared.isAllowed() {
                found.append("Notifications must be on, or you won't see the reminder.")
            }
        }
        problems = found
    }

    // MARK: Following a drive

    /// iOS woke us up: look at the recent past, then watch what happens next.
    private func wakeUp() async {
        guard store.isOn, !isTracking, !isCheckingHistory else { return }
        isCheckingHistory = true
        defer { isCheckingHistory = false }

        await withBackgroundTime {
            let now = Date()
            let since = max(self.store.handledUntil, now.addingTimeInterval(-Self.lookBack))
            let past = ParkingDetector.replay(await self.motionHistory(since: since), now: now)
            guard self.store.isOn else { return }
            if let parkedAt = past.parkedAt {
                await self.parked(at: parkedAt)
            } else {
                self.startTracking(with: past.detector)
            }
        }
    }

    private func startTracking(with detector: ParkingDetector) {
        guard location.authorizationStatus == .authorizedAlways else { return }
        self.detector = detector
        isTracking = true
        trackingStarted = Date()
        location.allowsBackgroundLocationUpdates = true
        location.startUpdatingLocation()
        motion.startActivityUpdates(to: .main) { activity in
            guard let sample = activity.flatMap(MotionSample.init) else { return }
            Task { @MainActor in await self.received(sample) }
        }
    }

    private func stopTracking() {
        isTracking = false
        detector = ParkingDetector()
        motion.stopActivityUpdates()
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
    }

    private func received(_ sample: MotionSample) async {
        guard isTracking else { return }
        let wasDriving = detector.isDriving
        let parkedAt = detector.add(sample)
        if !wasDriving && detector.isDriving { Reminder.shared.clear() } // drove off, so the old reminder is over
        if let parkedAt { await parked(at: parkedAt) }
    }

    private func received(_ place: CLLocation) async {
        guard isTracking else { return }
        let now = Date()
        detector.addSpeed(place.speed, at: now)
        if let parkedAt = detector.check(at: now) {
            await parked(at: parkedAt)
        } else if !detector.isDriving && now.timeIntervalSince(trackingStarted) > Self.waitForDriving {
            stopTracking() // you moved, but not by car
        }
    }

    // MARK: Parked

    private func parked(at date: Date) async {
        store.handledUntil = date
        await withBackgroundTime {
            if Date().timeIntervalSince(date) <= Self.latestReminder {
                await self.remind(parkedAt: date, at: await self.currentLocation())
            }
            if self.isTracking && !self.detector.isDriving { self.stopTracking() }
        }
    }

    private func remind(parkedAt date: Date, at place: CLLocation?, isTest: Bool = false) async {
        if let place, !isTest, store.isSavedPlace(place) { return }
        let name = await parkingName(near: place)
        guard store.isOn || isTest else { return }
        store.lastParking = Parking(
            date: date,
            latitude: place?.coordinate.latitude,
            longitude: place?.coordinate.longitude,
            placeName: name,
            status: .waiting
        )
        await Reminder.shared.ask(placeName: name, after: isTest ? 5 : 1)
    }

    /// The reminder is sent whatever Google says: street parking is rarely on Google Maps.
    private func parkingName(near place: CLLocation?) async -> String? {
        let key = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            store.googleStatus = nil
            return nil
        }
        guard let place, place.horizontalAccuracy >= 0, place.horizontalAccuracy <= 200 else {
            store.googleStatus = "Google Maps was not asked, because your exact location wasn't known."
            return nil
        }
        let result = await GoogleParkingLookup.nearestParking(
            latitude: place.coordinate.latitude,
            longitude: place.coordinate.longitude,
            apiKey: key,
            bundleID: Bundle.main.bundleIdentifier ?? ""
        )
        switch result {
        case .found(let name):
            store.googleStatus = "Working. Last found: \(name)"
            return name
        case .nothingNearby:
            store.googleStatus = "Working. No parking listed near your last spot."
            return nil
        case .failed(let message):
            store.googleStatus = "Problem: \(message)"
            return nil
        }
    }

    // MARK: Buttons in the app

    /// Does everything a real parking does, at your current location.
    func sendTest() async {
        await Reminder.shared.askPermission()
        await withBackgroundTime {
            await self.remind(parkedAt: Date(), at: await self.currentLocation(), isTest: true)
        }
        await refreshProblems()
    }

    func neverAskHere() async {
        guard let place = await currentLocation() else { return }
        store.neverAsk(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude, name: "Saved place")
    }

    private func currentLocation() async -> CLLocation? {
        if isTracking { return location.location }
        guard [.authorizedAlways, .authorizedWhenInUse].contains(location.authorizationStatus) else { return nil }
        return await withCheckedContinuation { waiter in
            locationWaiters.append(waiter)
            location.requestLocation()
        }
    }

    private func answerWaiters(_ place: CLLocation?) {
        let waiters = locationWaiters
        locationWaiters = []
        waiters.forEach { $0.resume(returning: place) }
    }

    // MARK: Helpers

    private func motionHistory(since start: Date) async -> [MotionSample] {
        guard CMMotionActivityManager.isActivityAvailable() else { return [] }
        return await withCheckedContinuation { done in
            motion.queryActivityStarting(from: start, to: Date(), to: .main) { activities, _ in
                done.resume(returning: (activities ?? []).compactMap(MotionSample.init))
            }
        }
    }

    /// Asks iOS not to pause the app until the work is finished.
    private func withBackgroundTime(_ work: () async -> Void) async {
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        await work()
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }

    // MARK: iOS calls these

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            if !self.locationWaiters.isEmpty {
                self.answerWaiters(latest) // the app asked for this one itself
            } else if self.isTracking {
                await self.received(latest)
            } else {
                await self.wakeUp()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        Task { @MainActor in await self.wakeUp() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.answerWaiters(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.store.isOn && self.location.authorizationStatus == .authorizedWhenInUse {
                self.location.requestAlwaysAuthorization()
            }
            self.startWaiting()
            await self.refreshProblems()
        }
    }
}

private extension MotionSample {
    init?(_ activity: CMMotionActivity) {
        guard activity.confidence != .low else { return nil }
        let kind: Kind
        if activity.automotive { // also true while waiting at a red light
            kind = .driving
        } else if activity.walking || activity.running {
            kind = .onFoot
        } else if activity.stationary {
            kind = .still
        } else {
            kind = .other
        }
        self.init(date: activity.startDate, kind: kind)
    }
}
