import Foundation

/// Built-ins are immutable. A captured recipe embeds its profile, so deleting
/// a preset cannot alter photographs already in the library.
@MainActor @Observable final class ProfileStore {
    private struct State: Codable {
        var custom: [FilterProfile] = []
        var favourites: Set<String> = []
        var recent: [String] = []
    }
    private var state: State {
        didSet { defaults.set(try? JSONEncoder().encode(state), forKey: "profiles.v1") }
    }
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        state =
            defaults.data(forKey: "profiles.v1").flatMap { try? JSONDecoder().decode(State.self, from: $0) }
            ?? State()
    }
    var all: [FilterProfile] { FilterProfile.builtins + state.custom }
    var groups: [String] {
        FilterProfile.builtins.map(\.family).reduce(into: ["Favourites", "Recent", "Custom", "Film stocks"]) {
            if !$0.contains($1) { $0.append($1) }
        }
    }
    func profiles(in group: String) -> [FilterProfile] {
        switch group {
        case "Film stocks": all.filter { $0.family == "Kodak" || $0.family == "Fujifilm" }
        case "Favourites": all.filter { favourite($0) }
        case "Recent": state.recent.compactMap { id in all.first { $0.id == id } }
        default: all.filter { $0.family == group }
        }
    }
    func favourite(_ profile: FilterProfile) -> Bool { state.favourites.contains(profile.id) }
    func star(_ profile: FilterProfile) {
        if favourite(profile) {
            state.favourites.remove(profile.id)
        } else {
            state.favourites.insert(profile.id)
        }
    }
    func select(_ profile: FilterProfile) {
        state.recent = [profile.id] + state.recent.filter { $0 != profile.id }.prefix(11)
    }
    func save(_ profile: FilterProfile, duplicate: Bool = false) -> FilterProfile {
        var copy = profile
        if duplicate || profile.family != "Custom" { copy.id = UUID().uuidString }
        copy.family = "Custom"
        if duplicate { copy.name += " copy" }
        state.custom.removeAll { $0.id == copy.id }
        state.custom.append(copy)
        return copy
    }
    func delete(_ profile: FilterProfile) {
        state.custom.removeAll { $0.id == profile.id }
        state.recent.removeAll { $0 == profile.id }
        state.favourites.remove(profile.id)
    }
}
