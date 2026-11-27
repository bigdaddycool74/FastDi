import Foundation

/// Centralized build version and compile timestamp displayed in Settings to verify FlareStore / SideStore installs.
/// Run `./bump_version.ps1` on Windows (or update these constants) to increment the patch version and refresh the timestamp.
enum AppBuildInfo {
    /// Semantic version string (starts at 0.0.1 and increments on each release: 0.0.1 -> 0.0.2, etc.).
    static let version: String = "0.0.10"

    /// Build number integer.
    static let buildNumber: String = "10"

    /// Exact human-readable build timestamp.
    static let buildTimestamp: String = "Nov 27, 2026 18:55 EST"

    /// ISO-like compact build timestamp.
    static let buildTimestampISO: String = "2026-11-27 18:55 EST"

    /// Combined display string for Settings footer (e.g., "Version 0.0.1 • Built Nov 20, 2026 16:25 EST").
    static var fullDisplayString: String {
        "Version \(version) • Built \(buildTimestamp)"
    }
}
