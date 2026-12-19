import Combine
import CoreLocation
import Foundation

/// Whether the app may use location while it's open.
enum LocationPermission: Equatable {
    case notDetermined
    case allowed
    /// The user said no. They can change it in the Settings app.
    case denied
    /// Blocked by parental controls or a device policy; the user can't change it here.
    case restricted
}

enum LocationError: Error, Equatable {
    case notAllowed
    case unavailable

    var userMessage: String {
        switch self {
        case .notAllowed: return "Location access is off for Pulsechat."
        case .unavailable: return "Couldn't find your location. Check your connection and try again."
        }
    }
}

/// Reads the user's approximate location, once, as a geohash. Exact coordinates never leave this service.
protocol LocationServiceProtocol: AnyObject {
    /// The current permission, sent again whenever it changes (also after a trip to the Settings app).
    var permissionPublisher: AnyPublisher<LocationPermission, Never> { get }

    /// Shows the system "Allow location" prompt if the user hasn't answered it yet.
    func requestPermission()

    /// One approximate fix, rounded to a geohash of `Geohash.storedPrecision` characters.
    func currentGeohash() -> AnyPublisher<String, LocationError>
}

/// Core Location, "When in use", at reduced accuracy (Info.plist sets `NSLocationDefaultAccuracyReduced`).
/// Create on the main thread: Core Location calls back on the thread its manager was made on.
final class CoreLocationService: NSObject, LocationServiceProtocol, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let permissionSubject: CurrentValueSubject<LocationPermission, Never>
    private var pendingFixes: [(Result<String, LocationError>) -> Void] = []

    override init() {
        permissionSubject = CurrentValueSubject(Self.permission(from: manager.authorizationStatus))
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    var permissionPublisher: AnyPublisher<LocationPermission, Never> {
        permissionSubject.removeDuplicates().eraseToAnyPublisher()
    }

    func requestPermission() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    func currentGeohash() -> AnyPublisher<String, LocationError> {
        Future<String, LocationError> { [weak self] promise in
            guard let self else {
                promise(.failure(.unavailable))
                return
            }
            guard self.permissionSubject.value == .allowed else {
                promise(.failure(.notAllowed))
                return
            }
            self.pendingFixes.append(promise)
            // One request serves every caller waiting for a fix.
            if self.pendingFixes.count == 1 {
                self.manager.requestLocation()
            }
        }
        .eraseToAnyPublisher()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        permissionSubject.send(Self.permission(from: manager.authorizationStatus))
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let hash = Geohash.encode(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        finishPending(.success(hash))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // `requestLocation()` ends after one callback, so every error (even `.locationUnknown`) ends the wait.
        let denied = (error as? CLError)?.code == .denied
        finishPending(.failure(denied ? .notAllowed : .unavailable))
    }

    // MARK: - Helpers

    private func finishPending(_ result: Result<String, LocationError>) {
        let fixes = pendingFixes
        pendingFixes = []
        fixes.forEach { $0(result) }
    }

    private static func permission(from status: CLAuthorizationStatus) -> LocationPermission {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorizedWhenInUse, .authorizedAlways: return .allowed
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }
}
