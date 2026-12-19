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

    /// Called on the main actor for every accepted fix.
    @ObservationIgnored var onUpdate: ((VehicleState) -> Void)?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var previous: CLLocation?
    @ObservationIgnored private var compassHeading: Double?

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
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        manager.allowsBackgroundLocationUpdates = false
        previous = nil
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
            timestamp: location.timestamp
        )
        lastState = state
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
