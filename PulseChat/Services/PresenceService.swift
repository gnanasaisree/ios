import Combine
import FirebaseAuth
import FirebaseFirestore
import Foundation
import OSLog

enum PresenceError: Error, Equatable {
    case offline
    case failed(String)
}

/// Who's online, for the Match tab's "minds online nearby" count.
///
/// Spark plan (no Cloud Functions): each phone writes its own `presence/{uid}` and counts the others
/// with a Firestore count query. Any signed-in user can read these documents, so they hold only
/// a ~5 km geohash cell and a time: never coordinates, age, gender or the username.
protocol PresenceServiceProtocol: AnyObject {
    /// Marks the signed-in user online in the cell `geohash`, for the next `PresenceTiming.onlineWindow`.
    func heartbeat(geohash: String) -> AnyPublisher<Void, PresenceError>

    /// People active in the last `PresenceTiming.onlineWindow` in the cells covering `km` around `geohash`.
    /// Counts the signed-in user too, if their own heartbeat is in that window.
    func countOnline(near geohash: String, withinKm km: Int) -> AnyPublisher<Int, PresenceError>

    /// Removes the signed-in user's presence. Call before signing out, while still signed in.
    func goOffline()
}

enum PresenceTiming {
    /// How often an open Match tab sends a heartbeat and refreshes the count.
    static let refreshInterval: TimeInterval = 60
    /// Someone counts as online for this long after their last heartbeat.
    static let onlineWindow: TimeInterval = 120
}

/// Firestore layout: `presence/{uid}` = { geohash (5 characters), geohash4 (its first 4), lastActive }.
/// The count queries need two composite indexes; see `firestore.indexes.json` and FIREBASE_SETUP.md.
final class FirebasePresenceService: PresenceServiceProtocol {
    private static let log = Logger(subsystem: "com.pulsechat.app", category: "PresenceService")
    private let db: Firestore

    init(firestore: Firestore = Firestore.firestore()) {
        self.db = firestore
    }

    func heartbeat(geohash: String) -> AnyPublisher<Void, PresenceError> {
        guard Geohash.isValidStored(geohash) else {
            return Fail(error: .failed("Invalid geohash.")).eraseToAnyPublisher()
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        let ref = db.collection("presence").document(uid)
        let fields: [String: Any] = [
            "geohash": geohash,
            "geohash4": String(geohash.prefix(4)),
            "lastActive": FieldValue.serverTimestamp()
        ]

        return Future<Void, PresenceError> { promise in
            ref.setData(fields) { error in
                if let error {
                    promise(.failure(Self.presenceError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func countOnline(near geohash: String, withinKm km: Int) -> AnyPublisher<Int, PresenceError> {
        let area = NearbyArea.cells(around: geohash, withinKm: km)
        guard !area.cells.isEmpty else {
            return Just(0).setFailureType(to: PresenceError.self).eraseToAnyPublisher()
        }
        let field = area.precision == 5 ? "geohash" : "geohash4"
        let since = Timestamp(date: Date().addingTimeInterval(-PresenceTiming.onlineWindow))
        let query = db.collection("presence")
            .whereField(field, in: area.cells)
            .whereField("lastActive", isGreaterThan: since)

        return Future<Int, PresenceError> { promise in
            query.count.getAggregation(source: .server) { snapshot, error in
                if let error {
                    promise(.failure(Self.presenceError(from: error)))
                    return
                }
                promise(.success(snapshot?.count.intValue ?? 0))
            }
        }
        .eraseToAnyPublisher()
    }

    func goOffline() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        db.collection("presence").document(uid).delete()
    }

    private static func presenceError(from error: Error) -> PresenceError {
        let nsError = error as NSError
        // A missing index logs a link that creates it in the Firebase console.
        log.error("Presence failed: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) \(nsError.localizedDescription, privacy: .public)")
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
