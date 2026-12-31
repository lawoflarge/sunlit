import Foundation
import CoreLocation
import Observation
import SunlitCore

/// Where the device is.
///
/// Deliberately modest: one authorisation request, a coarse fix good enough for
/// solar geometry, and no background use. A tenth of a degree of latitude moves
/// sunrise by well under a minute, so there is nothing to gain from precise
/// accuracy and a permission prompt to lose.
@Observable
final class LocationProvider: NSObject {

    /// A one-shot request can complete at exactly the same coordinates.
    /// A failed or stale result still completes it, without selecting a place.
    struct Reading: Identifiable {
        let id = UUID()
        let coordinate: CLLocationCoordinate2D?
        let elevation: Double

        init(_ sample: CLLocation?, now: Date = Date()) {
            guard let sample, sample.horizontalAccuracy >= 0,
                  CLLocationCoordinate2DIsValid(sample.coordinate),
                  (-2...60).contains(now.timeIntervalSince(sample.timestamp)) else {
                coordinate = nil
                elevation = 0
                return
            }
            coordinate = sample.coordinate
            elevation = sample.verticalAccuracy > 0 ? max(0, sample.altitude) : 0
        }
    }

    private(set) var reading = Reading(nil)
    var coordinate: CLLocationCoordinate2D? { reading.coordinate }
    private(set) var authorisation: CLAuthorizationStatus = .notDetermined
    private(set) var isResolving: Bool = false

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorisation = manager.authorizationStatus
    }

    var hasAccess: Bool {
        authorisation == .authorizedWhenInUse || authorisation == .authorizedAlways
    }

    /// Request access only after a tap. An authorization grant triggers refresh.
    func requestPosition() {
        if authorisation == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            refresh()
        }
    }

    private func refresh() {
        guard hasAccess, !isResolving else { return }
        isResolving = true
        manager.requestLocation()
    }

    /// The current fix as a core Place, or nil when there is none yet.
    func currentPlace(named name: String) -> Place? {
        guard hasAccess, let coordinate else { return nil }
        return Place(
            name: name,
            geographic: Coordinates.Geographic(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                elevation: reading.elevation),
            timeZoneIdentifier: TimeZone.current.identifier,
            isCurrentLocation: true)
    }
}

extension LocationProvider: CLLocationManagerDelegate {

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorisation = manager.authorizationStatus
        if hasAccess {
            refresh()
        } else {
            reading = Reading(nil)
            isResolving = false
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        isResolving = false
        reading = Reading(hasAccess ? locations.last : nil)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        isResolving = false
        reading = Reading(nil)
    }
}
