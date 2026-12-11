import CoreLocation
import OloKit
import SwiftUI

/// Private by place (10 December 2026): name the places where every chat should be private (home,
/// a clinic, the office) and Olo turns Private on by itself when it opens there. The places and the
/// phone's location stay on this iPhone; the location is read once when Olo comes to the front,
/// only while it is in use, and is never sent anywhere.
@MainActor
final class PrivatePlaces: ObservableObject {
    static let key = "olo.privatePlaces"
    @Published private(set) var places: [PrivatePlace] = []
    @Published private(set) var problem: String?
    /// The place that turned Private on, so leaving it can turn Private off again.
    @Published private(set) var activeName: String?
    private let locator = LocationOnce()

    init() {
        if let data = UserDefaults.standard.data(forKey: PrivatePlaces.key), let list = try? JSONDecoder().decode([PrivatePlace].self, from: data) {
            places = list
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(places) { UserDefaults.standard.set(data, forKey: PrivatePlaces.key) }
    }

    /// Adds where the phone is now, under `name`.
    func addHere(name: String) async -> Bool {
        problem = nil
        guard let here = await locator.current() else {
            problem = "Olo could not find where you are. Allow Location for Olo (While Using the App) in Settings."
            return false
        }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        places.append(PrivatePlace(name: label.isEmpty ? "Private place" : label, latitude: here.coordinate.latitude, longitude: here.coordinate.longitude))
        save()
        return true
    }

    func remove(at offsets: IndexSet) {
        places.remove(atOffsets: offsets)
        save()
    }

    /// Lets the chat leave Private again when the place it was locked to has been removed.
    func release(_ model: AppModel) {
        guard let name = model.privatePlace, !places.contains(where: { $0.name == name }) else { return }
        model.privatePlace = nil
        activeName = nil
    }

    func remove(_ place: PrivatePlace) {
        places.removeAll { $0.id == place.id }
        save()
    }

    /// When Olo comes to the front: Private on inside a private place, and off again on leaving it
    /// (only if a place turned it on).
    func apply(to model: AppModel) async {
        guard !places.isEmpty, locator.allowed, let here = await locator.current() else { return }
        if let place = PrivatePlace.containing(latitude: here.coordinate.latitude, longitude: here.coordinate.longitude, in: places) {
            let arriving = model.privatePlace == nil
            // Locked on while here (AppModel.isPrivate): every chat in this place is private.
            model.privatePlace = place.name
            if !model.isPrivate { model.isPrivate = true; activeName = place.name }
            if arriving { model.banner = "Private is on at \(place.name). Nothing you ask here is kept." }
        } else if let name = model.privatePlace {
            model.privatePlace = nil
            if activeName != nil, model.isPrivate {
                model.isPrivate = false
                model.banner = "You have left \(name), so Private is off again."
            }
            activeName = nil
        }
    }
}

/// One location fix, asked for only while Olo is in use.
@MainActor
final class LocationOnce: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []
    private var asking: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var allowed: Bool {
        let s = manager.authorizationStatus
        return s == .authorizedWhenInUse || s == .authorizedAlways
    }

    func current() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                asking.append(c)
                manager.requestWhenInUseAuthorization()
            }
        }
        guard allowed else { return nil }
        if let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -120 { return recent }
        return await withCheckedContinuation { (c: CheckedContinuation<CLLocation?, Never>) in
            waiting.append(c)
            if waiting.count == 1 { manager.requestLocation() }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard manager.authorizationStatus != .notDetermined else { return }
            let list = self.asking; self.asking = []
            list.forEach { $0.resume() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.finish(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    private func finish(_ location: CLLocation?) {
        let list = waiting; waiting = []
        list.forEach { $0.resume(returning: location) }
    }
}

struct PrivatePlacesView: View {
    @EnvironmentObject var places: PrivatePlaces
    @EnvironmentObject var model: AppModel
    @State private var name = ""
    @State private var adding = false

    var body: some View {
        List {
            Section {
                ForEach(places.places) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name)
                        Text("Within \(Int(p.radius)) metres").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .onDelete { places.remove(at: $0); places.release(model) }
                if places.places.isEmpty { Text("No private places yet.").foregroundStyle(.secondary) }
            } footer: {
                Text("When Olo opens in one of these places, Private turns on: chats there are never stored, used for training or added to the Olo brain. Your location is checked on this iPhone when Olo comes to the front and is never sent.")
            }
            Section {
                TextField("Name, like Home or Clinic", text: $name)
                Button(adding ? "Finding where you are" : "Add where I am now") {
                    adding = true
                    Task { if await places.addHere(name: name) { name = "" }; adding = false }
                }
                .disabled(adding)
                if let problem = places.problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            } header: { Text("Add a place") }
        }
        .navigationTitle("Private places")
        .navigationBarTitleDisplayMode(.inline)
    }
}
