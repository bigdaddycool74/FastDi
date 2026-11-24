import Foundation
import Security
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Lightweight `Codable` state model shared between the main `FastDi` app and `FastDiWidgetExtension`.
///
/// Uses a resilient multi-channel sync architecture designed for third-party signed (FlareStore / Feather) builds:
/// 1. **App Group Container JSON File**: `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.07ebc045030d1934.1")/fastdi_widget_state.json`
/// 2. **App Group UserDefaults**: `UserDefaults(suiteName: "group.07ebc045030d1934.1")`
/// 3. **iCloud Key-Value Store (`NSUbiquitousKeyValueStore.default`)**: Shared across targets signed with wildcard `com.apple.developer.ubiquity-kvstore-identifier` (`M8CDNJ6X6H.*`) even when `.appex` `application-groups` are stripped by third-party signers
/// 4. **Shared Keychain (`kSecClassGenericPassword`)**: Fallback across same Team ID
struct SharedFastState: Codable, Equatable {
    /// Pre-provisioned App Group identifier from the user's provisioning profile.
    static let primaryAppGroupID = "group.07ebc045030d1934.1"
    /// Legacy App Group fallback identifier.
    static let legacyAppGroupID = "group.com.bigdaddycool74.FastDi"
    /// Key used inside `UserDefaults(suiteName: "group.07ebc045030d1934.1")`.
    static let userDefaultsKey = "fastdi.sharedFastState.v1"
    /// Key used inside `NSUbiquitousKeyValueStore.default` for lightweight widget JSON sync.
    static let ubiquitousKVStoreKey = "fastdi.widget.sharedFastState.v1.json"
    /// Legacy key used for backward compatibility.
    static let legacyPayloadKey = "fasting.widgetPayloadJSON"
    /// Shared container JSON file name inside `containerURL(forSecurityApplicationGroupIdentifier: "group.07ebc045030d1934.1")`.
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

    // MARK: - App Group Discovery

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

    // MARK: - Multi-Channel Save (App Group JSON File + App Group UserDefaults + NSUbiquitousKeyValueStore + Keychain)

    /// Writes `SharedFastState` across all channels and calls `WidgetCenter.shared.reloadAllTimelines()`:
    /// 1) JSON file inside `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.07ebc045030d1934.1")`
    /// 2) `UserDefaults(suiteName: "group.07ebc045030d1934.1")`
    /// 3) `NSUbiquitousKeyValueStore.default` (so the widget extension always receives the active fast even if third-party signing strips `.appex` App Groups)
    /// 4) Shared Keychain
    static func save(_ state: SharedFastState, reloadTimelines: Bool = true) {
        guard let encodedData = try? JSONEncoder().encode(state) else { return }

        // Channel 1: App Group Shared Container JSON File (`group.07ebc045030d1934.1/fastdi_widget_state.json`)
        if let primaryContainerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: primaryAppGroupID) {
            let fileURL = primaryContainerURL.appendingPathComponent(sharedContainerFileName)
            try? encodedData.write(to: fileURL, options: [.atomic])
        }
        for groupID in candidateAppGroupIDs where groupID != primaryAppGroupID {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent(sharedContainerFileName)
                try? encodedData.write(to: fileURL, options: [.atomic])
            }
        }

        // Channel 2: App Group UserDefaults (`UserDefaults(suiteName: "group.07ebc045030d1934.1")`)
        var stores: [UserDefaults] = []
        if let primarySuite = UserDefaults(suiteName: primaryAppGroupID) {
            stores.append(primarySuite)
        }
        for groupID in candidateAppGroupIDs where groupID != primaryAppGroupID {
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

        // Channel 3: NSUbiquitousKeyValueStore.default (works across app & widget under wildcard ubiquity-kvstore-identifier M8CDNJ6X6H.*)
        let kvStore = NSUbiquitousKeyValueStore.default
        kvStore.set(encodedData, forKey: ubiquitousKVStoreKey)
        if let jsonString = String(data: encodedData, encoding: .utf8) {
            kvStore.set(jsonString, forKey: "\(ubiquitousKVStoreKey).str")
        }
        kvStore.set(state.isFasting, forKey: "fastdi.widget.isFasting")
        if let startDate = state.startDate {
            kvStore.set(startDate.timeIntervalSince1970, forKey: "fastdi.widget.startDateEpoch")
        } else {
            kvStore.removeObject(forKey: "fastdi.widget.startDateEpoch")
        }
        kvStore.set(state.goalHours, forKey: "fastdi.widget.goalHours")
        kvStore.set(state.protocolName, forKey: "fastdi.widget.protocolName")
        kvStore.set(state.currentStage, forKey: "fastdi.widget.currentStage")
        kvStore.set(state.stageColorHex, forKey: "fastdi.widget.stageColorHex")
        if let lastCompleted = state.lastCompletedFastHours {
            kvStore.set(lastCompleted, forKey: "fastdi.widget.lastCompletedFastHours")
        }
        kvStore.set(state.updatedAt.timeIntervalSince1970, forKey: "fastdi.widget.updatedAtEpoch")
        _ = kvStore.synchronize()

        // Channel 4: Shared Keychain item fallback
        writeToSharedKeychain(encodedData)

        if reloadTimelines {
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadTimelines(ofKind: "FastDiWidget")
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    // MARK: - Multi-Channel Load (App Group Container JSON -> App Group UserDefaults -> NSUbiquitousKeyValueStore -> Keychain)

    /// Loads the latest `SharedFastState`.
    /// Checks `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.07ebc045030d1934.1")`
    /// and `UserDefaults(suiteName: "group.07ebc045030d1934.1")`, and whenever `containerURL` is `nil`
    /// (or holds stale data compared to iCloud KVS / Keychain), seamlessly reads from `NSUbiquitousKeyValueStore.default`.
    static func load() -> SharedFastState {
        var candidates: [SharedFastState] = []

        // 1. Check App Group Shared Container File (`group.07ebc045030d1934.1/fastdi_widget_state.json`)
        let primaryContainerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: primaryAppGroupID
        )
        if let primaryContainerURL {
            let fileURL = primaryContainerURL.appendingPathComponent(sharedContainerFileName)
            if let fileData = try? Data(contentsOf: fileURL),
               let decoded = try? JSONDecoder().decode(SharedFastState.self, from: fileData) {
                candidates.append(decoded)
            }
        }

        for groupID in candidateAppGroupIDs where groupID != primaryAppGroupID {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent(sharedContainerFileName)
                if let fileData = try? Data(contentsOf: fileURL),
                   let decoded = try? JSONDecoder().decode(SharedFastState.self, from: fileData) {
                    candidates.append(decoded)
                }
            }
        }

        // 2. Check App Group UserDefaults (`UserDefaults(suiteName: "group.07ebc045030d1934.1")`)
        for groupID in candidateAppGroupIDs {
            if let suite = UserDefaults(suiteName: groupID) {
                if let data = suite.data(forKey: userDefaultsKey),
                   let decoded = try? JSONDecoder().decode(SharedFastState.self, from: data) {
                    candidates.append(decoded)
                } else {
                    let isFasting = suite.bool(forKey: "isFasting")
                    let startTS = suite.double(forKey: "startDate")
                    if isFasting && startTS > 0 {
                        let goalH = suite.double(forKey: "goalHours")
                        let proto = suite.string(forKey: "protocolName") ?? suite.string(forKey: "fastType") ?? "Flexi"
                        candidates.append(
                            SharedFastState(
                                isFasting: true,
                                startDate: Date(timeIntervalSince1970: startTS),
                                goalHours: goalH > 0 ? goalH : 16.0,
                                protocolName: proto,
                                currentStage: suite.string(forKey: "currentStage") ?? "Fasting",
                                stageColorHex: suite.string(forKey: "stageColorHex") ?? "#F43F5E",
                                lastCompletedFastHours: suite.object(forKey: "lastCompletedFastHours") as? Double,
                                updatedAt: Date(timeIntervalSince1970: startTS)
                            )
                        )
                    }
                }
            }
        }

        // 3. Always check NSUbiquitousKeyValueStore.default (especially critical when primaryContainerURL == nil)
        if primaryContainerURL == nil || candidates.isEmpty || !candidates.contains(where: { $0.isFasting }) {
            if let kvsState = loadFromUbiquitousKeyValueStore() {
                candidates.append(kvsState)
            }
        } else if let kvsState = loadFromUbiquitousKeyValueStore() {
            candidates.append(kvsState)
        }

        // 4. Check Shared Keychain fallback
        if let keychainData = readFromSharedKeychain(),
           let decoded = try? JSONDecoder().decode(SharedFastState.self, from: keychainData) {
            candidates.append(decoded)
        }

        // Pick the most recent valid state (preferring active fast if timestamp is fresh)
        if let latest = candidates.max(by: { $0.updatedAt < $1.updatedAt }) {
            return latest
        }

        return SharedFastState(
            isFasting: false,
            startDate: nil,
            goalHours: 16.0,
            protocolName: "16:8"
        )
    }

    // MARK: - NSUbiquitousKeyValueStore Reader (Includes Backup Snapshot Fallback)

    private struct MinimalBackupSettingsPeek: Codable {
        let activeFastStartEpoch: TimeInterval?
        let targetFastHours: Double?
        let selectedPresetId: String?
    }

    private struct MinimalBackupSnapshotPeek: Codable {
        let ts: TimeInterval
        let settings: MinimalBackupSettingsPeek
    }

    private static func loadFromUbiquitousKeyValueStore() -> SharedFastState? {
        let kvStore = NSUbiquitousKeyValueStore.default
        _ = kvStore.synchronize()

        // 3A. Direct JSON Data in NSUbiquitousKeyValueStore
        if let data = kvStore.data(forKey: ubiquitousKVStoreKey),
           let decoded = try? JSONDecoder().decode(SharedFastState.self, from: data) {
            return decoded
        }

        // 3B. Direct JSON String in NSUbiquitousKeyValueStore
        if let jsonStr = kvStore.string(forKey: "\(ubiquitousKVStoreKey).str"),
           let data = jsonStr.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(SharedFastState.self, from: data) {
            return decoded
        }

        // 3C. Individual primitive keys in NSUbiquitousKeyValueStore
        let updatedEpoch = kvStore.double(forKey: "fastdi.widget.updatedAtEpoch")
        let isFasting = kvStore.bool(forKey: "fastdi.widget.isFasting")
        let startEpoch = kvStore.double(forKey: "fastdi.widget.startDateEpoch")
        if (isFasting && startEpoch > 0) || updatedEpoch > 0 {
            let goalHours = kvStore.double(forKey: "fastdi.widget.goalHours")
            let protocolName = kvStore.string(forKey: "fastdi.widget.protocolName") ?? "Flexi"
            let currentStage = kvStore.string(forKey: "fastdi.widget.currentStage") ?? (isFasting ? "Fasting" : "Ready to Fast")
            let stageColorHex = kvStore.string(forKey: "fastdi.widget.stageColorHex") ?? "#F43F5E"
            let lastCompleted = kvStore.double(forKey: "fastdi.widget.lastCompletedFastHours")
            return SharedFastState(
                isFasting: isFasting && startEpoch > 0,
                startDate: (isFasting && startEpoch > 0) ? Date(timeIntervalSince1970: startEpoch) : nil,
                goalHours: goalHours > 0 ? goalHours : 16.0,
                protocolName: protocolName,
                currentStage: currentStage,
                stageColorHex: stageColorHex,
                lastCompletedFastHours: lastCompleted > 0 ? lastCompleted : nil,
                updatedAt: updatedEpoch > 0 ? Date(timeIntervalSince1970: updatedEpoch) : Date(timeIntervalSince1970: max(startEpoch, 1))
            )
        }

        // 3D. Fallback to ICloudBackupManager's LZFSE-compressed backup snapshot in NSUbiquitousKeyValueStore
        if let compressedBackup = kvStore.data(forKey: "fastdi.icloud.backup.v1.lzfse"),
           let decompressed = try? (compressedBackup as NSData).decompressed(using: .lzfse) as Data,
           let peek = try? JSONDecoder().decode(MinimalBackupSnapshotPeek.self, from: decompressed) {
            let activeEpoch = peek.settings.activeFastStartEpoch ?? 0
            let isFastingNow = activeEpoch > 0
            let targetH = peek.settings.targetFastHours ?? 16.0
            let preset = peek.settings.selectedPresetId ?? "Flexi"
            return SharedFastState(
                isFasting: isFastingNow,
                startDate: isFastingNow ? Date(timeIntervalSince1970: activeEpoch) : nil,
                goalHours: targetH > 0 ? targetH : 16.0,
                protocolName: preset,
                currentStage: isFastingNow ? "Fasting" : "Ready to Fast",
                stageColorHex: "#F43F5E",
                lastCompletedFastHours: nil,
                updatedAt: Date(timeIntervalSince1970: peek.ts)
            )
        }

        return nil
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
