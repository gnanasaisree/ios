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
}

/// Firestore layout: `users/{uid}/private/profile` (owner only) holds
/// age, gender, showMe, onboardingStep and onboardingComplete.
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
                let data = snapshot.data() ?? [:]
                let isComplete = data["onboardingComplete"] as? Bool ?? false
                let savedStep = data["onboardingStep"] as? Int ?? 0
                if !isComplete {
                    // Move forward to S3, but never back from a later step.
                    fields["onboardingStep"] = max(savedStep, OnboardingStep.interests.rawValue)
                    fields["onboardingComplete"] = false
                }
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
