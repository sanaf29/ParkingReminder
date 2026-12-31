import Combine
import CoreLocation
import Foundation

struct Parking: Codable {
    enum Status: String, Codable { case waiting, paid, free }
    var date: Date
    var latitude: Double?
    var longitude: Double?
    var placeName: String?
    var status: Status
}

struct SavedPlace: Codable, Identifiable {
    var id = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
}

/// Everything the app remembers. It all stays on the phone.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    static let savedPlaceRadius: CLLocationDistance = 150

    @Published var isOn: Bool { didSet { defaults.set(isOn, forKey: "isOn") } }
    @Published var apiKey: String { didSet { defaults.set(apiKey, forKey: "apiKey") } }
    @Published var savedPlaces: [SavedPlace] { didSet { save(savedPlaces, "savedPlaces") } }
    @Published var lastParking: Parking? { didSet { save(lastParking, "lastParking") } }
    /// What Google said last time, shown on screen so key problems are easy to spot.
    @Published var googleStatus: String? { didSet { defaults.set(googleStatus, forKey: "googleStatus") } }
    /// Driving before this moment has already been dealt with.
    var handledUntil: Date { didSet { defaults.set(handledUntil, forKey: "handledUntil") } }

    private let defaults = UserDefaults.standard

    private init() {
        isOn = defaults.bool(forKey: "isOn")
        apiKey = defaults.string(forKey: "apiKey") ?? ""
        savedPlaces = Self.load("savedPlaces") ?? []
        lastParking = Self.load("lastParking")
        googleStatus = defaults.string(forKey: "googleStatus")
        handledUntil = defaults.object(forKey: "handledUntil") as? Date ?? .distantPast
    }

    func isSavedPlace(_ location: CLLocation) -> Bool {
        savedPlaces.contains {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: location) <= Self.savedPlaceRadius
        }
    }

    func neverAsk(latitude: Double, longitude: Double, name: String) {
        guard !isSavedPlace(CLLocation(latitude: latitude, longitude: longitude)) else { return }
        savedPlaces.append(SavedPlace(name: name, latitude: latitude, longitude: longitude))
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
