import CoreLocation
import Observation
import RoadtripCore

/// Wraps CLLocationManager: GPS position, speed and course, plus compass heading.
/// Keeps running in the background while a trip is active (UIBackgroundModes: location).
@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var lastState: VehicleState?
    /// When the last usable fix arrived, by the phone's clock (replays keep this fresh too).
    /// More than 10 seconds old while moving means weak GPS.
    @ObservationIgnored private(set) var lastFixAt: Date?
    /// True while a recorded drive is being played back instead of real GPS.
    private(set) var isReplaying = false

    /// Called on the main actor for every accepted fix.
    @ObservationIgnored var onUpdate: ((VehicleState) -> Void)?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var previous: CLLocation?
    @ObservationIgnored private var compassHeading: Double?
    @ObservationIgnored private var replayTask: Task<Void, Never>?

    override init() {
        super.init()
        authorization = manager.authorizationStatus
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 10
        manager.headingFilter = 5
    }

    func requestPermission() {
        if authorization == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    func start() {
        requestPermission()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func stop() {
        replayTask?.cancel()
        replayTask = nil
        isReplaying = false
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        manager.allowsBackgroundLocationUpdates = false
        previous = nil
        lastFixAt = nil
    }

    /// Feeds a recorded drive through the same path as live GPS, `speedFactor` times faster than it
    /// happened. Holds still while `pauseWhile` is true (e.g. while a story plays), like the web test drive.
    func replay(_ states: [VehicleState], speedFactor: Double,
                pauseWhile: @escaping @MainActor () -> Bool,
                onFinish: @escaping @MainActor () -> Void) {
        stop()
        isReplaying = true
        replayTask = Task { [weak self] in
            var previous: Date?
            for state in states {
                if let previous {
                    let wait = state.timestamp.timeIntervalSince(previous) / max(speedFactor, 0.1)
                    if wait > 0 { try? await Task.sleep(for: .seconds(min(wait, 10))) }
                }
                while pauseWhile(), !Task.isCancelled {
                    self?.lastFixAt = Date()
                    try? await Task.sleep(for: .milliseconds(250))
                }
                guard !Task.isCancelled, let self else { return }
                previous = state.timestamp
                self.lastFixAt = Date()
                self.lastState = state
                self.onUpdate?(state)
            }
            guard !Task.isCancelled, let self else { return }
            self.isReplaying = false
            onFinish()
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for location in locations { self.ingest(location) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in self.compassHeading = heading }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorization = status }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Location error: \(error.localizedDescription)")
    }

    // MARK: -

    private func ingest(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy < 100 else { return }

        var speed = location.speed
        var course = location.courseAccuracy >= 0 ? location.course : -1

        // Some fixes (and simulated routes) lack speed or course: derive them from the last fix.
        if let prev = previous {
            let moved = location.distance(from: prev)
            let elapsed = location.timestamp.timeIntervalSince(prev.timestamp)
            if speed < 0, elapsed > 0 { speed = moved / elapsed }
            if course < 0, moved > 15 {
                course = Geo.bearing(from: Coordinate(prev.coordinate), to: Coordinate(location.coordinate))
            }
        }
        previous = location

        let state = VehicleState(
            coordinate: Coordinate(location.coordinate),
            speed: speed,
            course: course,
            compassHeading: compassHeading,
            timestamp: location.timestamp,
            courseAccuracy: location.courseAccuracy >= 0 ? location.courseAccuracy : nil
        )
        lastState = state
        lastFixAt = Date()
        onUpdate?(state)
    }
}

extension Coordinate {
    init(_ c: CLLocationCoordinate2D) {
        self.init(latitude: c.latitude, longitude: c.longitude)
    }
}

extension CLLocationCoordinate2D {
    init(_ c: Coordinate) {
        self.init(latitude: c.latitude, longitude: c.longitude)
    }
}
