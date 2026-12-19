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

/// What S2 collects. The handle is public; everything else is private.
struct IdentityDetails: Equatable {
    var handle: String
    var age: Int
    var gender: Gender
    var showMe: ShowMe
}

enum ProfileError: Error, Equatable {
    case handleTaken
    case invalidHandle
    case tooYoung
    case offline
    case failed(String)

    var userMessage: String {
        switch self {
        case .handleTaken: return "That handle was just taken. Tap shuffle for a new one."
        case .invalidHandle: return "Handles are 3 to 20 letters, numbers or underscores, starting with a letter."
        case .tooYoung: return "Pulsechat is for people 18 and over."
        case .offline: return "You're offline. Check your connection and try again."
        case .failed: return "Something went wrong. Please try again."
        }
    }
}

/// Reads and writes the onboarding profile.
protocol ProfileServiceProtocol: AnyObject {
    /// Whether nobody else has the handle (it's free, or already this account's).
    func isHandleAvailable(_ handle: String) -> AnyPublisher<Bool, ProfileError>

    /// What S2 saved before, if anything, so the form opens filled in.
    func loadIdentity() -> AnyPublisher<IdentityDetails?, ProfileError>

    /// Reserves the handle and saves S2 in one transaction, then marks onboarding step 2 (S3) as next.
    func saveIdentity(_ identity: IdentityDetails) -> AnyPublisher<Void, ProfileError>
}

/// Firestore layout:
/// - `handles/{handle in lowercase}` → { uid, handle, createdAt }: keeps handles unique.
/// - `users/{uid}` (public): handle, and displayName = handle for the chat screens.
/// - `users/{uid}/private/profile` (owner only): age, gender, showMe, onboardingStep, onboardingComplete.
final class FirebaseProfileService: ProfileServiceProtocol {
    private let db: Firestore

    init(firestore: Firestore = Firestore.firestore()) {
        self.db = firestore
    }

    func isHandleAvailable(_ handle: String) -> AnyPublisher<Bool, ProfileError> {
        guard Handle.isValid(handle) else {
            return Fail(error: .invalidHandle).eraseToAnyPublisher()
        }
        let uid = Auth.auth().currentUser?.uid
        let ref = db.collection("handles").document(Handle.key(for: handle))

        return Future<Bool, ProfileError> { promise in
            ref.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                guard let snapshot, snapshot.exists else {
                    promise(.success(true))
                    return
                }
                promise(.success(snapshot.data()?["uid"] as? String == uid))
            }
        }
        .eraseToAnyPublisher()
    }

    func loadIdentity() -> AnyPublisher<IdentityDetails?, ProfileError> {
        guard let uid = Auth.auth().currentUser?.uid else {
            return Just(nil).setFailureType(to: ProfileError.self).eraseToAnyPublisher()
        }
        let userRef = db.collection("users").document(uid)
        let privateRef = userRef.collection("private").document("profile")

        return Future<IdentityDetails?, ProfileError> { promise in
            userRef.getDocument { userSnapshot, error in
                if let error {
                    promise(.failure(Self.profileError(from: error)))
                    return
                }
                privateRef.getDocument { privateSnapshot, error in
                    if let error {
                        promise(.failure(Self.profileError(from: error)))
                        return
                    }
                    let publicData = userSnapshot?.data() ?? [:]
                    let privateData = privateSnapshot?.data() ?? [:]
                    guard
                        let handle = publicData["handle"] as? String,
                        let age = privateData["age"] as? Int,
                        let gender = (privateData["gender"] as? String).flatMap(Gender.init(rawValue:)),
                        let showMe = (privateData["showMe"] as? String).flatMap(ShowMe.init(rawValue:))
                    else {
                        promise(.success(nil))
                        return
                    }
                    promise(.success(IdentityDetails(handle: handle, age: age, gender: gender, showMe: showMe)))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func saveIdentity(_ identity: IdentityDetails) -> AnyPublisher<Void, ProfileError> {
        let handle = identity.handle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Handle.isValid(handle) else {
            return Fail(error: .invalidHandle).eraseToAnyPublisher()
        }
        guard identity.age >= 18 else {
            return Fail(error: .tooYoung).eraseToAnyPublisher()
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }

        let db = self.db
        let handleRef = db.collection("handles").document(Handle.key(for: handle))
        let userRef = db.collection("users").document(uid)
        let privateRef = userRef.collection("private").document("profile")

        return Future<Void, ProfileError> { promise in
            db.runTransaction({ transaction, errorPointer -> Any? in
                let handleSnapshot: DocumentSnapshot
                let userSnapshot: DocumentSnapshot
                do {
                    handleSnapshot = try transaction.getDocument(handleRef)
                    userSnapshot = try transaction.getDocument(userRef)
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }

                if handleSnapshot.exists, handleSnapshot.data()?["uid"] as? String != uid {
                    errorPointer?.pointee = NSError(domain: "PulseChat", code: Self.handleTakenCode)
                    return nil
                }

                // Changing handle (going back to S2 later): free the old one.
                if let oldHandle = userSnapshot.data()?["handle"] as? String,
                   Handle.key(for: oldHandle) != Handle.key(for: handle) {
                    transaction.deleteDocument(db.collection("handles").document(Handle.key(for: oldHandle)))
                }

                if !handleSnapshot.exists {
                    transaction.setData([
                        "uid": uid,
                        "handle": handle,
                        "createdAt": FieldValue.serverTimestamp()
                    ], forDocument: handleRef)
                }

                var publicProfile: [String: Any] = [
                    "handle": handle,
                    "displayName": handle
                ]
                if userSnapshot.data()?["avatarColorHex"] == nil {
                    publicProfile["avatarColorHex"] = User.paletteHexes.randomElement() ?? User.paletteHexes[0]
                }
                transaction.setData(publicProfile, forDocument: userRef, merge: true)

                transaction.setData([
                    "age": identity.age,
                    "gender": identity.gender.rawValue,
                    "showMe": identity.showMe.rawValue,
                    "onboardingStep": OnboardingStep.interests.rawValue,
                    "onboardingComplete": false,
                    "updatedAt": FieldValue.serverTimestamp()
                ], forDocument: privateRef, merge: true)
                return nil
            }) { _, error in
                guard let error else {
                    promise(.success(()))
                    return
                }
                let nsError = error as NSError
                if nsError.domain == "PulseChat", nsError.code == Self.handleTakenCode {
                    promise(.failure(.handleTaken))
                } else {
                    promise(.failure(Self.profileError(from: error)))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    private static let handleTakenCode = 409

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
