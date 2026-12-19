import Combine
import FirebaseAuth
import FirebaseFirestore
import Foundation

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
}

/// Firestore layout:
/// - `users/{uid}` (public): interests, icebreaker { promptID, answer } (plus username, set at sign-up).
/// - `users/{uid}/private/profile` (owner only): age, gender, showMe, onboardingStep, onboardingComplete.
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

    private static func profileError(from error: Error) -> ProfileError {
        let nsError = error as NSError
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
