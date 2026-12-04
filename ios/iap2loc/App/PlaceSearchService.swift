import Foundation
import MapKit

/// A search hit. Coordinates are WGS-84, like everything the accessory sends.
struct Place: Identifiable {
    let id = UUID()
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var mapPoint: GeoPoint? = nil
}

/// Place-name search through MapKit: no API key, no account, and the results are in the same
/// coordinate space as the map the user is looking at.
enum PlaceSearchService {
    static func search(_ query: String, near: GeoPoint?, datum: MapDatum = MapDatum(), completion: @escaping (Result<[Place], Error>) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            completion(.success([]))
            return
        }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        if let near {
            request.region = MKCoordinateRegion(
                center: datum.map(near),
                latitudinalMeters: 80_000,
                longitudinalMeters: 80_000
            )
        }

        MKLocalSearch(request: request).start { response, error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                    return
                }
                let places = (response?.mapItems ?? []).compactMap { item -> Place? in
                    guard let name = item.name else { return nil }
                    let coordinate = item.placemark.coordinate
                    guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
                    let address = [item.placemark.thoroughfare,
                                   item.placemark.subLocality,
                                   item.placemark.locality,
                                   item.placemark.administrativeArea]
                        .compactMap { $0 }
                        .joined(separator: " ")
                    // The search results live in the map's datum; the app stores WGS-84.
                    let point = datum.wgs(fromMap: coordinate)
                    return Place(name: name, address: address,
                                 latitude: point.latitude, longitude: point.longitude,
                                 mapPoint: GeoPoint(coordinate.latitude, coordinate.longitude))
                }
                completion(.success(places))
            }
        }
    }
}
