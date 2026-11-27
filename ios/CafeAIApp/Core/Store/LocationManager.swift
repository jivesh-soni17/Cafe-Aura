import CoreLocation
import Foundation

@MainActor
final class LocationManager: NSObject, ObservableObject {
    @Published var currentCoordinate: CLLocationCoordinate2D?
    @Published var resolvedAddress: String = ""
    @Published var isLocating = false
    @Published var errorMessage: String?

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestCurrentLocation() {
        errorMessage = nil
        isLocating = true
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .denied || status == .restricted {
            isLocating = false
            errorMessage = "Location access denied. Enable it in iOS Settings."
        } else {
            manager.requestLocation()
        }
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                if self.isLocating {
                    manager.requestLocation()
                }
            } else if status == .denied || status == .restricted {
                self.isLocating = false
                self.errorMessage = "Location permission denied."
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.currentCoordinate = loc.coordinate
            self.isLocating = false
            if let placemarks = try? await self.geocoder.reverseGeocodeLocation(loc),
               let pm = placemarks.first {
                let parts = [pm.name, pm.subLocality, pm.locality].compactMap { $0 }.filter { !$0.isEmpty }
                if !parts.isEmpty {
                    self.resolvedAddress = parts.joined(separator: ", ")
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.isLocating = false
            self?.errorMessage = "Unable to fetch GPS location: \(error.localizedDescription)"
        }
    }
}
