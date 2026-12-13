import Foundation

/// Centralized build version and compile timestamp displayed in Settings to verify FlareStore / SideStore installs.
/// Run `./bump_version.ps1` on Windows (or update these constants) to increment the patch version and refresh the timestamp.
enum AppBuildInfo {
    /// Semantic version string (starts at 0.0.1 and increments on each release: 0.0.1 -> 0.0.2, etc.).
    static let version: String = "0.0.17"

    /// Build number integer.
    static let buildNumber: String = "17"

    /// Exact human-readable build timestamp.
    static let buildTimestamp: String = "Dec 13, 2026 14:52 EST"

    /// ISO-like compact build timestamp.
    static let buildTimestampISO: String = "2026-12-13 14:52 EST"
}
