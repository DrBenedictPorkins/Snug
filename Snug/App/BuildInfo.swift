import Foundation

/// Version, build and environment of the running binary, for the About and
/// splash screens.
struct BuildInfo {
    enum Environment: String {
        case dev = "DEV"
        case prod = "PROD"
    }

    let version: String
    let build: String
    let buildDate: Date?
    /// When this copy of the app was installed or last updated.
    let installDate: Date?
    let environment: Environment

    init(bundle: Bundle = .main) {
        version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        // The executable's modification date is the time it was linked.
        buildDate = bundle.executableURL
            .flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path) }
            .flatMap { $0[.modificationDate] as? Date }
        // Installing or updating writes a new app bundle directory.
        installDate = (try? FileManager.default.attributesOfItem(atPath: bundle.bundleURL.path))
            .flatMap { $0[.creationDate] as? Date }
        #if DEBUG
        environment = .dev
        #else
        environment = .prod
        #endif
    }
}
