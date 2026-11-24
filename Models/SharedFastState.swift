import Foundation
import Security
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Lightweight `Codable` state model shared between the main `FastDi` app and `FastDiWidgetExtension`
/// via `UserDefaults(suiteName: "group.07ebc045030d1934.1")` (plus shared container JSON file & Keychain fallback).
struct SharedFastState: Codable, Equatable {
    /// Pre-provisioned App Group identifier from the user's provisioning profile.
    static let primaryAppGroupID = "group.07ebc045030d1934.1"
    /// Legacy App Group fallback identifier.
    static let legacyAppGroupID = "group.com.bigdaddycool74.FastDi"
    /// Key used inside `UserDefaults(suiteName: "group.07ebc045030d1934.1")`.
    static let userDefaultsKey = "fastdi.sharedFastState.v1"
    /// Legacy key used for backward compatibility.
    static let legacyPayloadKey = "fasting.widgetPayloadJSON"
    /// Shared container JSON file name.
    static let sharedContainerFileName = "fastdi_widget_state.json"

    let isFasting: Bool
    let startDate: Date?
    let goalHours: Double
    let protocolName: String
    let currentStage: String
    let stageColorHex: String
    let lastCompletedFastHours: Double?
    let updatedAt: Date

    init(
        isFasting: Bool,
        startDate: Date?,
        goalHours: Double,
        protocolName: String,
        currentStage: String = "Ready to Fast",
        stageColorHex: String = "#F43F5E",
        lastCompletedFastHours: Double? = nil,
        updatedAt: Date = .now
    ) {
        self.isFasting = isFasting
        self.startDate = startDate
        self.goalHours = goalHours
        self.protocolName = protocolName
        self.currentStage = currentStage
        self.stageColorHex = stageColorHex
        self.lastCompletedFastHours = lastCompletedFastHours
        self.updatedAt = updatedAt
    }

    /// Resolved target goal hours (defaults to `16.0` for gauge/bar progression when in Flexi / 0h mode).
    var effectiveGoalHours: Double {
        goalHours > 0 ? goalHours : 16.0
    }

    /// Short goal badge label (e.g., `"16h"` or `"24h"`).
    var goalShortLabel: String {
        let hours = Int(effectiveGoalHours.rounded())
        return "\(hours)h"
    }

    // MARK: - App Group Persistence (`UserDefaults(suiteName: "group.07ebc045030d1934.1")`)

    /// Candidate App Group identifiers prioritized with `group.07ebc045030d1934.1` first.
    static var candidateAppGroupIDs: [String] {
        var groups: [String] = [primaryAppGroupID, legacyAppGroupID]
        if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
            let hostBundleId: String
            if let range = bundleId.range(of: ".widget", options: [.backwards, .caseInsensitive]) {
                hostBundleId = String(bundleId[..<range.lowerBound])
            } else if let range = bundleId.range(of: ".FastDiWidget", options: [.backwards, .caseInsensitive]) {
                hostBundleId = String(bundleId[..<range.lowerBound])
            } else {
                hostBundleId = bundleId
            }
            let dynamicGroup = "group.\(hostBundleId)"
            if !groups.contains(dynamicGroup) {
                groups.append(dynamicGroup)
            }
        }
        return groups
    }

    /// Saves `SharedFastState` into `UserDefaults(suiteName: "group.07ebc045030d1934.1")`,
    /// shared App Group container file, and shared Keychain, then reloads all WidgetKit timelines.
    static func save(_ state: SharedFastState, reloadTimelines: Bool = true) {
        guard let encodedData = try? JSONEncoder().encode(state) else { return }

        // 1. Primary App Group UserDefaults: UserDefaults(suiteName: "group.07ebc045030d1934.1")
        var stores: [UserDefaults] = []
        for groupID in candidateAppGroupIDs {
            if let suite = UserDefaults(suiteName: groupID) {
                stores.append(suite)
            }
        }
        stores.append(.standard)

        for store in stores {
            store.set(encodedData, forKey: userDefaultsKey)
            store.set(encodedData, forKey: legacyPayloadKey)
            store.set(state.isFasting, forKey: "isFasting")
            if let startDate = state.startDate {
                store.set(startDate.timeIntervalSince1970, forKey: "startDate")
            } else {
                store.removeObject(forKey: "startDate")
            }
            store.set(state.goalHours, forKey: "goalHours")
            store.set(state.protocolName, forKey: "protocolName")
            store.set(state.protocolName, forKey: "fastType")
            store.set(state.currentStage, forKey: "currentStage")
            store.set(state.stageColorHex, forKey: "stageColorHex")
            if let lastCompleted = state.lastCompletedFastHours {
                store.set(lastCompleted, forKey: "lastCompletedFastHours")
            }
            store.synchronize()
        }

        // 2. App Group Shared Container File (`fastdi_widget_state.json`)
        for groupID in candidateAppGroupIDs {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent(sharedContainerFileName)
                try? encodedData.write(to: fileURL, options: [.atomic])
            }
        }

        // 3. Shared Keychain item fallback
        writeToSharedKeychain(encodedData)

        if reloadTimelines {
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    /// Loads the latest `SharedFastState` from `UserDefaults(suiteName: "group.07ebc045030d1934.1")`
    /// (falling back to the App Group container file or Keychain if needed).
    static func load() -> SharedFastState {
        // 1. Primary App Group UserDefaults (`group.07ebc045030d1934.1`)
        for groupID in candidateAppGroupIDs {
            if let suite = UserDefaults(suiteName: groupID) {
                if let data = suite.data(forKey: userDefaultsKey),
                   let decoded = try? JSONDecoder().decode(SharedFastState.self, from: data) {
                    return decoded
                }
                let isFasting = suite.bool(forKey: "isFasting")
                let startTS = suite.double(forKey: "startDate")
                let goalHours = suite.double(forKey: "goalHours")
                let protocolName = suite.string(forKey: "protocolName") ?? suite.string(forKey: "fastType")
                let lastCompleted = suite.object(forKey: "lastCompletedFastHours") as? Double
                if isFasting && startTS > 0 {
                    return SharedFastState(
                        isFasting: true,
                        startDate: Date(timeIntervalSince1970: startTS),
                        goalHours: goalHours > 0 ? goalHours : 16.0,
                        protocolName: protocolName ?? "16:8",
                        currentStage: suite.string(forKey: "currentStage") ?? "Fasting",
                        stageColorHex: suite.string(forKey: "stageColorHex") ?? "#F43F5E",
                        lastCompletedFastHours: lastCompleted
                    )
                } else if protocolName != nil || goalHours > 0 || lastCompleted != nil {
                    return SharedFastState(
                        isFasting: false,
                        startDate: nil,
                        goalHours: goalHours > 0 ? goalHours : 16.0,
                        protocolName: protocolName ?? "16:8",
                        currentStage: "Ready to Fast",
                        stageColorHex: "#9CA3AF",
                        lastCompletedFastHours: lastCompleted
                    )
                }
            }
        }

        // 2. App Group Shared Container File (`fastdi_widget_state.json`)
        for groupID in candidateAppGroupIDs {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent(sharedContainerFileName)
                if let fileData = try? Data(contentsOf: fileURL),
                   let decoded = try? JSONDecoder().decode(SharedFastState.self, from: fileData) {
                    return decoded
                }
            }
        }

        // 3. Shared Keychain item fallback
        if let keychainData = readFromSharedKeychain(),
           let decoded = try? JSONDecoder().decode(SharedFastState.self, from: keychainData) {
            return decoded
        }

        return SharedFastState(
            isFasting: false,
            startDate: nil,
            goalHours: 16.0,
            protocolName: "16:8"
        )
    }

    // MARK: - Keychain Helpers

    private static func writeToSharedKeychain(_ data: Data) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.fastdi.shared.widget.v1",
            kSecAttrAccount as String: "activeFastPayload"
        ]
        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            _ = SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    private static func readFromSharedKeychain() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.fastdi.shared.widget.v1",
            kSecAttrAccount as String: "activeFastPayload",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return data
    }
}
