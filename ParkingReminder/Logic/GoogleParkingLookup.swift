import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Asks Google Maps (Places API, "Nearby Search") for the closest parking lot or garage.
enum GoogleParkingLookup {
    enum Result: Equatable {
        case found(String)
        case nothingNearby
        case failed(String)
    }

    static let radiusInMetres = 100.0

    static func nearestParking(latitude: Double, longitude: Double, apiKey: String, bundleID: String) async -> Result {
        let request = makeRequest(latitude: latitude, longitude: longitude, apiKey: apiKey, bundleID: bundleID)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return parse(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            return .failed("Could not reach Google: \(error.localizedDescription)")
        }
    }

    static func makeRequest(latitude: Double, longitude: Double, apiKey: String, bundleID: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:searchNearby")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 8 // iOS gives us little time in the background
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue("places.displayName", forHTTPHeaderField: "X-Goog-FieldMask")
        // Lets the key be locked to this app in Google Cloud.
        request.setValue(bundleID, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        let body: [String: Any] = [
            "includedTypes": ["parking", "parking_lot", "parking_garage"],
            "maxResultCount": 1,
            "rankPreference": "DISTANCE",
            "locationRestriction": [
                "circle": [
                    "center": ["latitude": latitude, "longitude": longitude],
                    "radius": radiusInMetres
                ] as [String: Any]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func parse(_ data: Data, status: Int) -> Result {
        struct Answer: Decodable {
            struct Place: Decodable {
                struct Name: Decodable { let text: String }
                let displayName: Name?
            }
            struct Problem: Decodable { let message: String }
            let places: [Place]?
            let error: Problem?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            return .failed("Google sent an answer the app could not read (code \(status)).")
        }
        if let error = answer.error { return .failed(error.message) }
        guard status == 200 else { return .failed("Google answered with code \(status).") }
        guard let place = answer.places?.first else { return .nothingNearby }
        return .found(place.displayName?.text ?? "a parking lot")
    }
}
