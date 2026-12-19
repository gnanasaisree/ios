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

    /// The cell a geohash names: its latitude and longitude ranges in degrees. Nil if it has other characters.
    static func bounds(of hash: String) -> (latitude: ClosedRange<Double>, longitude: ClosedRange<Double>)? {
        var latRange = (-90.0, 90.0)
        var lonRange = (-180.0, 180.0)
        var isLongitudeBit = true

        for character in hash {
            guard let value = alphabet.firstIndex(of: character) else { return nil }
            for shift in stride(from: 4, through: 0, by: -1) {
                let isUpperHalf = (value >> shift) & 1 == 1
                if isLongitudeBit {
                    let mid = (lonRange.0 + lonRange.1) / 2
                    if isUpperHalf { lonRange.0 = mid } else { lonRange.1 = mid }
                } else {
                    let mid = (latRange.0 + latRange.1) / 2
                    if isUpperHalf { latRange.0 = mid } else { latRange.1 = mid }
                }
                isLongitudeBit.toggle()
            }
        }
        return (latRange.0...latRange.1, lonRange.0...lonRange.1)
    }

    /// The cells of `precision` characters in a square `rings` cells out from the cell containing `hash`:
    /// 1 ring is 3 × 3 cells, 2 rings 5 × 5. Wraps around the date line and stops at the poles.
    static func cells(around hash: String, precision: Int, rings: Int) -> [String] {
        let prefix = String(hash.prefix(precision))
        guard prefix.count == precision, let box = bounds(of: prefix) else { return [] }

        let height = box.latitude.upperBound - box.latitude.lowerBound
        let width = box.longitude.upperBound - box.longitude.lowerBound
        let centerLat = (box.latitude.lowerBound + box.latitude.upperBound) / 2
        let centerLon = (box.longitude.lowerBound + box.longitude.upperBound) / 2

        var seen = Set<String>()
        var result: [String] = []
        for row in -rings...rings {
            let lat = centerLat + Double(row) * height
            guard lat > -90, lat < 90 else { continue }
            for column in -rings...rings {
                var lon = centerLon + Double(column) * width
                if lon >= 180 { lon -= 360 }
                if lon < -180 { lon += 360 }
                let cell = encode(latitude: lat, longitude: lon, precision: precision)
                if seen.insert(cell).inserted {
                    result.append(cell)
                }
            }
        }
        return result
    }
}

/// Which geohash cells cover each "Show people within" distance. Counting is by whole cells,
/// so it covers a square a little larger than the circle: fine for an approximate online count.
/// At most 25 cells, under Firestore's limit of 30 values in one `in` query.
enum NearbyArea {
    struct Plan: Equatable {
        /// 5: search the `geohash` field; 4: search `geohash4`.
        let precision: Int
        let rings: Int
    }

    static func plan(forKm km: Int) -> Plan {
        switch km {
        case ...5: return Plan(precision: 5, rings: 1)    // 3 × 3 cells of ~5 km: ±7 km
        case ...10: return Plan(precision: 5, rings: 2)   // 5 × 5 cells of ~5 km: ±12 km
        case ...25: return Plan(precision: 4, rings: 1)   // 3 × 3 cells of ~39 × 20 km: ±29 km
        default: return Plan(precision: 4, rings: 2)      // 5 × 5 cells of ~39 × 20 km: ±49 km
        }
    }

    static func cells(around hash: String, withinKm km: Int) -> (precision: Int, cells: [String]) {
        let plan = plan(forKm: km)
        return (plan.precision, Geohash.cells(around: hash, precision: plan.precision, rings: plan.rings))
    }
}
