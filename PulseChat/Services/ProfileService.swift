import Combine
import FirebaseAuth
import FirebaseFirestore
import Foundation
import OSLog

/// "I am" on S2. Private: used only for matching, never shown.
enum Gender: String, CaseIterable, Codable {
    case man
    case woman
    case nonBinary = "nonbinary"

    var title: String {
        switch self {
        case .man: return "Man"
        case .woman: return "Woman"
        case .nonBinary: return "Non-binary"
        }
    }
}

/// "Show me" on S2. Private: used only for matching, never shown.
enum ShowMe: String, CaseIterable, Codable {
    case men
    case women
    case everyone

    var title: String {
        switch self {
        case .men: return "Men"
        case .women: return "Women"
        case .everyone: return "Everyone"
        }
    }
}

/// What S2 collects. All of it is private: used only for matching, never shown.
/// The public name is the username chosen right after sign-in.
struct IdentityDetails: Equatable {
    var age: Int
    var gender: Gender
    var showMe: ShowMe
}

/// S3 interest chips. Built into the app for now; may move to `config/app` in Firestore later.
/// Keep the count limits in step with `isValidInterests()` in `firestore.rules`.
enum InterestCatalog {
    static let all = [
        "Music", "Late night drives", "Movies", "Tech", "Books", "Coffee",
        "Gaming", "Travel", "Food", "Fitness", "Art"
    ]
    static let minimum = 3
    static let maximum = 4
}

/// S3 icebreaker prompts. The ID is what's saved, so wording can change without breaking saved answers.
/// Never reuse or renumber an ID.
struct IcebreakerPrompt: Identifiable, Equatable {
    let id: String
    let text: String

    static let answerLimit = 100

    static let all = [
        IcebreakerPrompt(id: "perfect_sunday", text: "A perfect Sunday…"),
        IcebreakerPrompt(id: "late_night_food", text: "Best late night food is…"),
        IcebreakerPrompt(id: "unpopular_opinion", text: "My unpopular opinion…"),
        IcebreakerPrompt(id: "on_repeat", text: "The song I have on repeat…"),
        IcebreakerPrompt(id: "talk_for_hours", text: "I could talk for hours about…"),
        IcebreakerPrompt(id: "small_win", text: "A small thing that makes my day…"),
        IcebreakerPrompt(id: "next_trip", text: "Next place I want to go…"),
        IcebreakerPrompt(id: "comfort_show", text: "My comfort show is…")
    ]

    static func with(id: String) -> IcebreakerPrompt? {
        all.first { $0.id == id }
    }
}

/// What S3 collects. All of it is public: shown on match cards and requests.
struct InterestsDetails: Equatable {
    var interests: [String]
    var promptID: String
    var answer: String
}

/// S3b "Show people within": how far away a match may be. Private: used only for matching.
/// 5 km is the smallest step because the stored location is a 5-character geohash (a cell of about 5 km).
/// Keep `options` in step with `isValidDistance()` in `firestore.rules`.
enum MatchDistance {
    static let options = [5, 10, 25, 50]
    static let defaultKm = 10
}

/// What S3b saves. With location: an approximate geohash and a distance.
/// Campus only (location denied, campus verified): both nil, and the user matches on My campus only.
struct LocationChoice: Equatable {
    var geohash: String?
    var maxDistanceKm: Int?

    static func campusOnly() -> LocationChoice {
        LocationChoice(geohash: nil, maxDistanceKm: nil)
    }
}

/// What S3b needs to open: the saved distance, if any, and whether My campus is available instead.
struct SavedLocation: Equatable {
    var maxDistanceKm: Int?
    var isCampusVerified: Bool
}

/// What the Match tab (S4) shows and matches with.
struct MatchProfile: Equatable {
    /// Public: the "You show up as" card.
    var username: String
    var icebreaker: InterestsDetails?
    /// Private: the saved ~5 km cell and "Show people within" from S3b. Nil for campus-only users.
    var geohash: String?
    var maxDistanceKm: Int?
    var isCampusVerified: Bool
}

/// "Requests from" in Settings: who can send this user a message request.
enum RequestsFrom: String, CaseIterable, Codable {
    case everyone
    case campus

    var title: String {
        switch self {
        case .everyone: return "Everyone"
        case .campus: return "My campus only"
        }
    }
}

/// The Privacy section of Settings (S12). Private, stored in `users/{uid}/private/profile.settings`.
/// Keep the keys in step with `isValidSettings()` in `firestore.rules`.
struct PrivacySettings: Equatable {
    /// Show "~3 km away" to matches. Off hides the distance on your cards.
    var showDistance = true
    var typingIndicators = true
    /// Off by default. When off, you don't see others' read receipts either.
    var readReceipts = false
    var requestsFrom: RequestsFrom = .everyone
}

/// Someone this user blocked: `users/{uid}/blocks/{blockedUid}` = { username, createdAt }.
/// Created by Report and block (S11); listed and removed in Settings.
struct BlockedPerson: Identifiable, Equatable {
    let id: String
    let username: String
}

enum ProfileError: Error, Equatable {
    case tooYoung
    case offline
    case failed(String)

    var userMessage: String {
        switch self {
        case .tooYoung: return "Pulsechat is for people 18 and over."
        case .offline: return "You're offline. Check your connection and try again."
        case .failed: return "Something went wrong. Please try again."
        }
    }
}

/// Reads and writes the onboarding profile.
protocol ProfileServiceProtocol: AnyObject {
    /// What S2 saved before, if anything, so the form opens filled in.
    func loadIdentity() -> AnyPublisher<IdentityDetails?, ProfileError>

    /// Saves S2. During onboarding it also marks step 2 (S3, interests) as next.
    /// Once onboarding is complete, saving again (e.g. from Settings later) leaves the progress alone.
    func saveIdentity(_ identity: IdentityDetails) -> AnyPublisher<Void, ProfileError>

    /// What S3 saved before, if anything.
    func loadInterests() -> AnyPublisher<InterestsDetails?, ProfileError>

    /// Saves S3 to the public profile. During onboarding it also marks step 3 (location) as next.
    func saveInterests(_ details: InterestsDetails) -> AnyPublisher<Void, ProfileError>

    /// What S3b saved before, and whether the campus email is verified.
    func loadLocation() -> AnyPublisher<SavedLocation, ProfileError>

    /// Saves S3b to the private profile and marks onboarding complete.
    func saveLocation(_ choice: LocationChoice) -> AnyPublisher<Void, ProfileError>

    /// Everything the Match tab needs, from the public and private profiles.
    func loadMatchProfile() -> AnyPublisher<MatchProfile, ProfileError>

    /// Replaces the saved ~5 km cell after the user has moved. Leaves the distance and progress alone.
    func updateGeohash(_ geohash: String) -> AnyPublisher<Void, ProfileError>

    /// Settings → Match preferences: a new "Show people within" distance. Only for users with a location.
    func updateMaxDistance(_ km: Int) -> AnyPublisher<Void, ProfileError>

    /// Settings → Privacy. Defaults when nothing was saved yet.
    func loadPrivacySettings() -> AnyPublisher<PrivacySettings, ProfileError>
    func savePrivacySettings(_ settings: PrivacySettings) -> AnyPublisher<Void, ProfileError>

    /// Settings → Blocked people.
    func loadBlockedPeople() -> AnyPublisher<[BlockedPerson], ProfileError>
    func unblock(_ userID: String) -> AnyPublisher<Void, ProfileError>

    /// Delete account: removes the public and private profile, blocks and presence.
    /// The username stays reserved (`usernames`, `accounts`), so no one else can take it.
    func deleteProfileData() -> AnyPublisher<Void, ProfileError>
}

/// Firestore layout:
/// - `users/{uid}` (public): interests, icebreaker { promptID, answer } (plus username, set at sign-up).
/// - `users/{uid}/private/profile` (owner only): age, gender, showMe, geohash, maxDistanceKm,
///   campusVerified, onboardingStep, onboardingComplete.
final class FirebaseProfileService: ProfileServiceProtocol {
    private let db: Firestore

    init(firestore: Firestore = Firestore.firestore()) {
        self.db = firestore
    }

    func loadIdentity() -> AnyPublisher<IdentityDetails?, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Just(nil).setFailureType(to: ProfileError.self).eraseToAnyPublisher()
        }
        let privateRef = db.collection("users").document(uid).collection("private").document("profile")

        return Future<IdentityDetails?, ProfileError> { promise in
            privateRef.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                let data = snapshot?.data() ?? [:]
                guard
                    let age = data["age"] as? Int,
                    let gender = (data["gender"] as? String).flatMap(Gender.init(rawValue:)),
                    let showMe = (data["showMe"] as? String).flatMap(ShowMe.init(rawValue:))
                else {
                    promise(.success(nil))
                    return
                }
                promise(.success(IdentityDetails(age: age, gender: gender, showMe: showMe)))
            }
        }
        .eraseToAnyPublisher()
    }

    func saveIdentity(_ identity: IdentityDetails) -> AnyPublisher<Void, ProfileError> {
        guard identity.age >= 18 else {
            return Fail(error: .tooYoung).eraseToAnyPublisher()
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }

        let db = self.db
        let privateRef = db.collection("users").document(uid).collection("private").document("profile")

        return Future<Void, ProfileError> { promise in
            db.runTransaction({ transaction, errorPointer -> Any? in
                let snapshot: DocumentSnapshot
                do {
                    snapshot = try transaction.getDocument(privateRef)
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }

                var fields: [String: Any] = [
                    "age": identity.age,
                    "gender": identity.gender.rawValue,
                    "showMe": identity.showMe.rawValue,
                    "updatedAt": FieldValue.serverTimestamp()
                ]
                fields.merge(Self.progressFields(after: snapshot, next: .interests)) { _, new in new }
                transaction.setData(fields, forDocument: privateRef, merge: true)
                return nil
            }) { _, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func loadInterests() -> AnyPublisher<InterestsDetails?, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Just(nil).setFailureType(to: ProfileError.self).eraseToAnyPublisher()
        }
        let userRef = db.collection("users").document(uid)

        return Future<InterestsDetails?, ProfileError> { promise in
            userRef.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                let data = snapshot?.data() ?? [:]
                let icebreaker = data["icebreaker"] as? [String: Any] ?? [:]
                guard
                    let interests = data["interests"] as? [String],
                    let promptID = icebreaker["promptID"] as? String,
                    let answer = icebreaker["answer"] as? String
                else {
                    promise(.success(nil))
                    return
                }
                promise(.success(InterestsDetails(interests: interests, promptID: promptID, answer: answer)))
            }
        }
        .eraseToAnyPublisher()
    }

    func saveInterests(_ details: InterestsDetails) -> AnyPublisher<Void, ProfileError> {
        let answer = details.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (InterestCatalog.minimum...InterestCatalog.maximum).contains(details.interests.count),
              IcebreakerPrompt.with(id: details.promptID) != nil,
              !answer.isEmpty, answer.count <= IcebreakerPrompt.answerLimit else {
            return Fail(error: .failed("Invalid interests or icebreaker.")).eraseToAnyPublisher()
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }

        let db = self.db
        let userRef = db.collection("users").document(uid)
        let privateRef = userRef.collection("private").document("profile")

        return Future<Void, ProfileError> { promise in
            db.runTransaction({ transaction, errorPointer -> Any? in
                let snapshot: DocumentSnapshot
                do {
                    snapshot = try transaction.getDocument(privateRef)
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }

                // Replace both fields whole (not merged), so an earlier, longer list doesn't linger.
                transaction.updateData([
                    "interests": details.interests,
                    "icebreaker": ["promptID": details.promptID, "answer": answer]
                ], forDocument: userRef)

                var progress = Self.progressFields(after: snapshot, next: .location)
                if !progress.isEmpty {
                    progress["updatedAt"] = FieldValue.serverTimestamp()
                    transaction.setData(progress, forDocument: privateRef, merge: true)
                }
                return nil
            }) { _, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func loadLocation() -> AnyPublisher<SavedLocation, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Just(SavedLocation(maxDistanceKm: nil, isCampusVerified: false))
                .setFailureType(to: ProfileError.self)
                .eraseToAnyPublisher()
        }
        let privateRef = db.collection("users").document(uid).collection("private").document("profile")

        return Future<SavedLocation, ProfileError> { promise in
            privateRef.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                let data = snapshot?.data() ?? [:]
                let distance = (data["maxDistanceKm"] as? Int).flatMap { MatchDistance.options.contains($0) ? $0 : nil }
                promise(.success(SavedLocation(
                    maxDistanceKm: distance,
                    isCampusVerified: data["campusVerified"] as? Bool ?? false
                )))
            }
        }
        .eraseToAnyPublisher()
    }

    func saveLocation(_ choice: LocationChoice) -> AnyPublisher<Void, ProfileError> {
        switch (choice.geohash, choice.maxDistanceKm) {
        case (nil, nil):
            break
        case let (hash?, distance?) where Geohash.isValidStored(hash) && MatchDistance.options.contains(distance):
            break
        default:
            return Fail(error: .failed("Invalid location or distance.")).eraseToAnyPublisher()
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }

        let privateRef = db.collection("users").document(uid).collection("private").document("profile")
        // Campus only clears any location saved earlier, so an old position isn't used for Nearby.
        let fields: [String: Any] = [
            "geohash": choice.geohash ?? FieldValue.delete(),
            "maxDistanceKm": choice.maxDistanceKm ?? FieldValue.delete(),
            "onboardingStep": OnboardingStep.location.rawValue,
            "onboardingComplete": true,
            "updatedAt": FieldValue.serverTimestamp()
        ]

        return Future<Void, ProfileError> { promise in
            privateRef.setData(fields, merge: true) { error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func loadMatchProfile() -> AnyPublisher<MatchProfile, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let userRef = db.collection("users").document(uid)
        let privateRef = userRef.collection("private").document("profile")

        return Future<MatchProfile, ProfileError> { promise in
            userRef.getDocument { userSnapshot, userError in
                if let userError {
                    promise(.failure(Self.profileError(from: userError)))
                    return
                }
                privateRef.getDocument { privateSnapshot, privateError in
                    if let privateError {
                        promise(.failure(Self.profileError(from: privateError)))
                        return
                    }
                    let user = userSnapshot?.data() ?? [:]
                    let secret = privateSnapshot?.data() ?? [:]

                    let icebreakerData = user["icebreaker"] as? [String: Any] ?? [:]
                    var icebreaker: InterestsDetails?
                    if let promptID = icebreakerData["promptID"] as? String,
                       let answer = icebreakerData["answer"] as? String {
                        icebreaker = InterestsDetails(
                            interests: user["interests"] as? [String] ?? [],
                            promptID: promptID,
                            answer: answer
                        )
                    }
                    let geohash = (secret["geohash"] as? String).flatMap { Geohash.isValidStored($0) ? $0 : nil }
                    let distance = (secret["maxDistanceKm"] as? Int).flatMap { MatchDistance.options.contains($0) ? $0 : nil }

                    promise(.success(MatchProfile(
                        username: user["username"] as? String ?? "",
                        icebreaker: icebreaker,
                        geohash: geohash,
                        maxDistanceKm: distance,
                        isCampusVerified: secret["campusVerified"] as? Bool ?? false
                    )))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func updateGeohash(_ geohash: String) -> AnyPublisher<Void, ProfileError> {
        guard Geohash.isValidStored(geohash) else {
            return Fail(error: .failed("Invalid geohash.")).eraseToAnyPublisher()
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let privateRef = db.collection("users").document(uid).collection("private").document("profile")

        return Future<Void, ProfileError> { promise in
            privateRef.setData([
                "geohash": geohash,
                "updatedAt": FieldValue.serverTimestamp()
            ], merge: true) { error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func updateMaxDistance(_ km: Int) -> AnyPublisher<Void, ProfileError> {
        guard MatchDistance.options.contains(km) else {
            return Fail(error: .failed("Invalid distance.")).eraseToAnyPublisher()
        }
        return writePrivate(["maxDistanceKm": km])
    }

    func loadPrivacySettings() -> AnyPublisher<PrivacySettings, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let privateRef = db.collection("users").document(uid).collection("private").document("profile")

        return Future<PrivacySettings, ProfileError> { promise in
            privateRef.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                let data = snapshot?.data()?["settings"] as? [String: Any] ?? [:]
                var settings = PrivacySettings()
                if let value = data["showDistance"] as? Bool { settings.showDistance = value }
                if let value = data["typingIndicators"] as? Bool { settings.typingIndicators = value }
                if let value = data["readReceipts"] as? Bool { settings.readReceipts = value }
                if let value = (data["requestsFrom"] as? String).flatMap(RequestsFrom.init(rawValue:)) {
                    settings.requestsFrom = value
                }
                promise(.success(settings))
            }
        }
        .eraseToAnyPublisher()
    }

    func savePrivacySettings(_ settings: PrivacySettings) -> AnyPublisher<Void, ProfileError> {
        writePrivate(["settings": [
            "showDistance": settings.showDistance,
            "typingIndicators": settings.typingIndicators,
            "readReceipts": settings.readReceipts,
            "requestsFrom": settings.requestsFrom.rawValue
        ]])
    }

    func loadBlockedPeople() -> AnyPublisher<[BlockedPerson], ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let blocksRef = db.collection("users").document(uid).collection("blocks")

        return Future<[BlockedPerson], ProfileError> { promise in
            blocksRef.order(by: "username").getDocuments { snapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                let people = snapshot?.documents.map {
                    BlockedPerson(id: $0.documentID, username: $0.data()["username"] as? String ?? "Unknown")
                } ?? []
                promise(.success(people))
            }
        }
        .eraseToAnyPublisher()
    }

    func unblock(_ userID: String) -> AnyPublisher<Void, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let ref = db.collection("users").document(uid).collection("blocks").document(userID)

        return Future<Void, ProfileError> { promise in
            ref.delete { error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func deleteProfileData() -> AnyPublisher<Void, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let db = self.db
        let userRef = db.collection("users").document(uid)

        return Future<Void, ProfileError> { promise in
            userRef.collection("blocks").getDocuments { snapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                let batch = db.batch()
                snapshot?.documents.forEach { batch.deleteDocument($0.reference) }
                batch.deleteDocument(userRef.collection("private").document("profile"))
                batch.deleteDocument(db.collection("presence").document(uid))
                batch.deleteDocument(userRef)
                batch.commit { error in
                    if let error {
                        promise(.failure(Self.profileError(from: error)))
                    } else {
                        promise(.success(()))
                    }
                }
            }
        }
        .eraseToAnyPublisher()
    }

    /// Merges `fields` into the private profile.
    private func writePrivate(_ fields: [String: Any]) -> AnyPublisher<Void, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let privateRef = db.collection("users").document(uid).collection("private").document("profile")
        var fields = fields
        fields["updatedAt"] = FieldValue.serverTimestamp()

        return Future<Void, ProfileError> { promise in
            privateRef.setData(fields, merge: true) { error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    /// During onboarding: move forward to `next`, never back from a later step.
    /// Once onboarding is complete: nothing, so editing later doesn't reset progress.
    private static func progressFields(after snapshot: DocumentSnapshot, next: OnboardingStep) -> [String: Any] {
        let data = snapshot.data() ?? [:]
        guard !(data["onboardingComplete"] as? Bool ?? false) else { return [:] }
        let savedStep = data["onboardingStep"] as? Int ?? 0
        return [
            "onboardingStep": max(savedStep, next.rawValue),
            "onboardingComplete": false
        ]
    }

    private static let log = Logger(subsystem: "com.pulsechat.app", category: "ProfileService")

    private static func profileError(from error: Error) -> ProfileError {
        let nsError = error as NSError
        // The screen shows a generic message; the real reason (e.g. permission denied by the rules) goes here.
        log.error("Profile save/load failed: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) \(nsError.localizedDescription, privacy: .public)")
        if nsError.domain == FirestoreErrorDomain,
           nsError.code == FirestoreErrorCode.Code.unavailable.rawValue {
            return .offline
        }
        if nsError.domain == NSURLErrorDomain {
            return .offline
        }
        return .failed(error.localizedDescription)
    }
}
