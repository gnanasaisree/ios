import Foundation

/// The app's version, read from the built app's Info.plist.
/// Change it in Xcode: PulseChat target → General → Identity → Version (`MARKETING_VERSION`)
/// and Build (`CURRENT_PROJECT_VERSION`). Every screen that shows it updates automatically.
enum AppVersion {
    /// e.g. "1.2"
    static var version: String {
        value(for: "CFBundleShortVersionString")
    }

    /// e.g. "3"
    static var build: String {
        value(for: "CFBundleVersion")
    }

    /// e.g. "Version 1.2 (3)"
    static var displayString: String {
        "Version \(version) (\(build))"
    }

    private static func value(for key: String, in bundle: Bundle = .main) -> String {
        (bundle.object(forInfoDictionaryKey: key) as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? "?"
    }
}
