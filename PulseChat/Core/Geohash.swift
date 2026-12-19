import Foundation

/// Turns a coordinate into a geohash: a short string naming a grid cell that contains it.
/// Pulsechat stores only 5 characters, a cell of about 5 km × 5 km, never the coordinate itself.
enum Geohash {
    /// Characters stored for a user's location. Keep in step with `isValidGeohash()` in `firestore.rules`.
    static let storedPrecision = 5

    private static let alphabet = Array("0123456789bcdefghjkmnpqrstuvwxyz")

    /// The geohash of `precision` characters for a latitude and longitude in degrees.
    static func encode(latitude: Double, longitude: Double, precision: Int = storedPrecision) -> String {
        var latRange = (-90.0, 90.0)
        var lonRange = (-180.0, 180.0)
        var hash = ""
        hash.reserveCapacity(precision)

        var isLongitudeBit = true
        var bit = 0
        var index = 0

        while hash.count < precision {
            if isLongitudeBit {
                let mid = (lonRange.0 + lonRange.1) / 2
                if longitude >= mid {
                    index = index * 2 + 1
                    lonRange.0 = mid
                } else {
                    index *= 2
                    lonRange.1 = mid
                }
            } else {
                let mid = (latRange.0 + latRange.1) / 2
                if latitude >= mid {
                    index = index * 2 + 1
                    latRange.0 = mid
                } else {
                    index *= 2
                    latRange.1 = mid
                }
            }
            isLongitudeBit.toggle()

            bit += 1
            if bit == 5 {
                hash.append(alphabet[index])
                bit = 0
                index = 0
            }
        }
        return hash
    }

    /// True for a geohash of the stored length made only of geohash characters.
    static func isValidStored(_ hash: String) -> Bool {
        hash.count == storedPrecision && hash.allSatisfy(alphabet.contains)
    }
}
