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
    /// Shared container JSON file name inside `containerURL(forSecurityApplicationGroupIdentifier: "group.07ebc045030d1934.1")`.
    static let sharedContainerFileName = "fastdi_widget_state.json"

    /// Serial background queue so multi-channel widget I/O (disk, UserDefaults, KVS, Keychain, WidgetKit)
    /// never blocks the Main Thread during app launch or tab switching.
    private static let ioQueue = DispatchQueue(label: "com.fastdi.sharedFastState.io", qos: .utility)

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

    // MARK: - Shared Metabolic Stage Metadata (App + Widget)

    /// Single source of truth for widget stage title and hex color across `FastDi` and `FastDiWidgetExtension`.
    static func stageMetadata(forElapsedHours hours: Double, isFasting: Bool) -> (title: String, colorHex: String) {
        guard isFasting else {
            return ("Ready to Fast", "#9CA3AF")
        }
        switch hours {
        case ..<4:
            return ("Anabolic", "#38BDF8")
        case 4..<16:
            return ("Catabolic", "#F59E0B")
        case 16..<24:
            return ("Fat Burning", "#FF943D")
        case 24..<72:
            return ("Ketosis", "#F43F5E")
        default:
            return ("Deep Ketosis", "#A855F7")
        }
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
        ioQueue.async {
            performSave(state, reloadTimelines: reloadTimelines)
        }
    }

    private static func performSave(_ state: SharedFastState, reloadTimelines: Bool) {
        guard let encodedData = try? JSONEncoder().encode(state) else { return }

        // Channel 1: App Group Shared Container JSON File (`group.07ebc045030d1934.1/fastdi_widget_state.json`)
        for groupID in candidateAppGroupIDs {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent(sharedContainerFileName)
                try? encodedData.write(to: fileURL, options: [.atomic])
            }
        }

        // Channel 2: App Group UserDefaults (`UserDefaults(suiteName: "group.07ebc045030d1934.1")`)
        let stores: [UserDefaults] = candidateAppGroupIDs.compactMap { UserDefaults(suiteName: $0) }

        for store in stores {
            store.set(encodedData, forKey: userDefaultsKey)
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
            if let lastCompleted = state.lastCompletedFastHours, lastCompleted > 0 {
                store.set(lastCompleted, forKey: "lastCompletedFastHours")
            } else {
                store.removeObject(forKey: "lastCompletedFastHours")
            }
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
        if let lastCompleted = state.lastCompletedFastHours, lastCompleted > 0 {
            kvStore.set(lastCompleted, forKey: "fastdi.widget.lastCompletedFastHours")
        } else {
            kvStore.removeObject(forKey: "fastdi.widget.lastCompletedFastHours")
        }
        kvStore.set(state.updatedAt.timeIntervalSince1970, forKey: "fastdi.widget.updatedAtEpoch")
        _ = kvStore.synchronize()

        // Channel 4: Shared Keychain item fallback
        writeToSharedKeychain(encodedData)

        if reloadTimelines {
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadTimelines(ofKind: "FastDiWidget")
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
        for groupID in candidateAppGroupIDs {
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
                        let resolvedGoal = (proto == "Flexi") ? 0.0 : (goalH > 0 ? goalH : 16.0)
                        let lastCompleted = suite.double(forKey: "lastCompletedFastHours")
                        candidates.append(
                            SharedFastState(
                                isFasting: true,
                                startDate: Date(timeIntervalSince1970: startTS),
                                goalHours: resolvedGoal,
                                protocolName: proto,
                                currentStage: suite.string(forKey: "currentStage") ?? "Fasting",
                                stageColorHex: suite.string(forKey: "stageColorHex") ?? "#F43F5E",
                                lastCompletedFastHours: lastCompleted > 0 ? lastCompleted : nil,
                                updatedAt: Date(timeIntervalSince1970: startTS)
                            )
                        )
                    }
                }
            }
        }

        // 3. Always check NSUbiquitousKeyValueStore.default (essential when App Group container is unavailable)
        if let kvsState = loadFromUbiquitousKeyValueStore() {
            candidates.append(kvsState)
        }

        // 4. Check Shared Keychain fallback
        if let keychainData = readFromSharedKeychain(),
           let decoded = try? JSONDecoder().decode(SharedFastState.self, from: keychainData) {
            candidates.append(decoded)
        }

        // Pick the most recent valid state and sanitize missing/corrupt fields gracefully
        if let latest = candidates.max(by: { $0.updatedAt < $1.updatedAt }) {
            return latest.sanitized()
        }

        return SharedFastState(
            isFasting: false,
            startDate: nil,
            goalHours: 0.0,
            protocolName: "Flexi"
        )
    }

    /// Ensures missing/empty strings, negative goal values, or inconsistent `isFasting`/`startDate` pairs
    /// never cause broken UI or NaN math in `FastDiWidget`.
    private func sanitized() -> SharedFastState {
        let validActive = isFasting && startDate != nil
        let validStart = validActive ? startDate : nil
        let cleanProtocol = protocolName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanStage = currentStage.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHex = stageColorHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let validGoal = goalHours.isFinite && goalHours >= 0 ? goalHours : 0.0
        let validLastCompleted: Double? = {
            guard let h = lastCompletedFastHours, h.isFinite, h > 0 else { return nil }
            return h
        }()

        return SharedFastState(
            isFasting: validActive,
            startDate: validStart,
            goalHours: validGoal,
            protocolName: cleanProtocol.isEmpty ? (validGoal > 0 ? "\(Int(validGoal.rounded()))h" : "Flexi") : cleanProtocol,
            currentStage: cleanStage.isEmpty ? (validActive ? "Fasting" : "Ready to Fast") : cleanStage,
            stageColorHex: cleanHex.isEmpty ? "#F43F5E" : cleanHex,
            lastCompletedFastHours: validLastCompleted,
            updatedAt: updatedAt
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
            let resolvedGoal = (protocolName == "Flexi") ? 0.0 : (goalHours > 0 ? goalHours : 16.0)
            let currentStage = kvStore.string(forKey: "fastdi.widget.currentStage") ?? (isFasting ? "Fasting" : "Ready to Fast")
            let stageColorHex = kvStore.string(forKey: "fastdi.widget.stageColorHex") ?? "#F43F5E"
            let lastCompleted = kvStore.double(forKey: "fastdi.widget.lastCompletedFastHours")
            return SharedFastState(
                isFasting: isFasting && startEpoch > 0,
                startDate: (isFasting && startEpoch > 0) ? Date(timeIntervalSince1970: startEpoch) : nil,
                goalHours: resolvedGoal,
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
            let preset = peek.settings.selectedPresetId ?? "Flexi"
            let targetH = peek.settings.targetFastHours ?? 0.0
            let resolvedGoal = (preset == "Flexi" || targetH <= 0) ? 0.0 : targetH
            return SharedFastState(
                isFasting: isFastingNow,
                startDate: isFastingNow ? Date(timeIntervalSince1970: activeEpoch) : nil,
                goalHours: resolvedGoal,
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
