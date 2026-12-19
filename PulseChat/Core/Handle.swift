import Foundation

/// The public name everyone sees, e.g. `QuietComet_42` (DESIGN.md §9: AdjectiveNoun_NN).
/// Not the private login username: that one is only for signing in and is never shown.
enum Handle {
    static let adjectives = [
        "Quiet", "Lunar", "Night", "Silver", "Gentle", "Wild", "Golden", "Hidden", "Bright", "Calm",
        "Cosmic", "Velvet", "Misty", "Brave", "Swift", "Sunny", "Amber", "Crimson", "Indigo", "Coral",
        "Rusty", "Dreamy", "Curious", "Witty", "Mellow", "Breezy", "Frosty", "Stormy", "Lucky", "Cozy",
        "Electric", "Hazy", "Neon", "Rapid", "Sleepy", "Tidal", "Urban", "Vivid", "Zesty", "Kind"
    ]

    static let nouns = [
        "Comet", "Drift", "Owl", "Fox", "River", "Maple", "Echo", "Harbor", "Lantern", "Meadow",
        "Nova", "Orbit", "Panda", "Quill", "Raven", "Sparrow", "Tiger", "Willow", "Pixel", "Cedar",
        "Falcon", "Garnet", "Iris", "Jasper", "Koala", "Lotus", "Moth", "Otter", "Pebble", "Sage",
        "Thistle", "Breeze", "Cloud", "Dune", "Ember", "Fern", "Glacier", "Heron", "Island", "Wave"
    ]

    /// A fresh random handle, e.g. `MistyHeron_57`.
    static func generate() -> String {
        let adjective = adjectives.randomElement() ?? "Quiet"
        let noun = nouns.randomElement() ?? "Comet"
        return "\(adjective)\(noun)_\(Int.random(in: 10...99))"
    }

    /// Handles are unique ignoring case: `QuietComet_42` and `quietcomet_42` are the same handle.
    /// This is the Firestore document ID under `handles/`.
    static func key(for handle: String) -> String {
        handle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 3 to 20 characters: letters, numbers and underscores, starting with a letter.
    static func isValid(_ handle: String) -> Bool {
        handle.trimmingCharacters(in: .whitespacesAndNewlines)
            .range(of: "^[A-Za-z][A-Za-z0-9_]{2,19}$", options: .regularExpression) != nil
    }
}
