import CoreLocation
import MapKit
import SwiftUI

struct LiveLocationMapView: View {
    let order: CafeOrder

    private var distanceText: String {
        let rider = CLLocation(latitude: order.riderLat, longitude: order.riderLng)
        let dest = CLLocation(latitude: order.deliveryLat, longitude: order.deliveryLng)
        let meters = rider.distance(from: dest)
        if meters < 1000 {
            return "\(max(10, Int(meters))) m away"
        }
        return String(format: "%.1f km away", meters / 1000.0)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RouteMapRepresentable(
                cafeCoord: CLLocationCoordinate2D(latitude: order.cafeLat, longitude: order.cafeLng),
                riderCoord: CLLocationCoordinate2D(latitude: order.riderLat, longitude: order.riderLng),
                deliveryCoord: CLLocationCoordinate2D(latitude: order.deliveryLat, longitude: order.deliveryLng),
                riderTitle: order.riderName,
                orderStatus: order.status
            )
            .frame(height: 225)
            .clipShape(RoundedRectangle(cornerRadius: 18))

            HStack(spacing: 6) {
                Circle()
                    .fill(order.status == "Completed" ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(order.status == "Completed" ? "Arrived at Destination" : "Live GPS • \(distanceText)")
                    .font(.caption2.weight(.bold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .padding(12)
        }
        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
    }
}

private struct RouteMapRepresentable: UIViewRepresentable {
    let cafeCoord: CLLocationCoordinate2D
    let riderCoord: CLLocationCoordinate2D
    let deliveryCoord: CLLocationCoordinate2D
    let riderTitle: String
    let orderStatus: String

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll
        return map
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        mapView.removeOverlays(mapView.overlays)
        mapView.removeAnnotations(mapView.annotations)

        let cafePin = CafeMapPin(coordinate: cafeCoord, title: "Cafe Aura", kind: .cafe)
        let destPin = CafeMapPin(coordinate: deliveryCoord, title: "Delivery Point", kind: .destination)
        let riderPin = CafeMapPin(coordinate: riderCoord, title: riderTitle, kind: .rider)
        mapView.addAnnotations([cafePin, destPin, riderPin])

        let routePoints = [cafeCoord, riderCoord, deliveryCoord]
        let polyline = MKPolyline(coordinates: routePoints, count: routePoints.count)
        mapView.addOverlay(polyline)

        if !context.coordinator.didFitBounds {
            context.coordinator.didFitBounds = true
            let rect = polyline.boundingMapRect
            let padded = mapView.mapRectThatFits(rect, edgePadding: UIEdgeInsets(top: 52, left: 42, bottom: 38, right: 42))
            mapView.setVisibleMapRect(padded, animated: false)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var didFitBounds = false

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let poly = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: poly)
                renderer.strokeColor = UIColor(red: 0.11, green: 0.50, blue: 0.29, alpha: 0.9)
                renderer.lineWidth = 4
                renderer.lineDashPattern = [6, 4]
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? CafeMapPin else { return nil }
            let id = "CafeMapPin_\(pin.kind.rawValue)"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
            view.annotation = annotation
            view.canShowCallout = true
            switch pin.kind {
            case .cafe:
                view.markerTintColor = UIColor(red: 0.48, green: 0.24, blue: 0.11, alpha: 1.0)
                view.glyphImage = UIImage(systemName: "cup.and.saucer.fill")
            case .destination:
                view.markerTintColor = .systemBlue
                view.glyphImage = UIImage(systemName: "house.fill")
            case .rider:
                view.markerTintColor = .systemGreen
                view.glyphImage = UIImage(systemName: "bicycle")
                view.displayPriority = .required
            }
            return view
        }
    }
}

private final class CafeMapPin: NSObject, MKAnnotation {
    enum Kind: String {
        case cafe
        case destination
        case rider
    }

    let coordinate: CLLocationCoordinate2D
    let title: String?
    let kind: Kind

    init(coordinate: CLLocationCoordinate2D, title: String, kind: Kind) {
        self.coordinate = coordinate
        self.title = title
        self.kind = kind
    }
}
