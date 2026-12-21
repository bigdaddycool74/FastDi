import Foundation
import SwiftData
import SwiftUI

@main
struct FastingApp: App {
    @State private var timerManager = TimerManager()
    @State private var themeManager = ThemeManager()
    @State private var healthKitManager = HealthKitManager()
    @State private var iCloudBackupManager = ICloudBackupManager()
    @Environment(\.scenePhase) private var scenePhase

    private static let appSchema = Schema([
        FastRecord.self,
        WeightRecord.self
    ])

    private static var sandboxStoreURL: URL {
        let appSupportDir = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(
            at: appSupportDir,
            withIntermediateDirectories: true
        )
        return appSupportDir.appendingPathComponent("default.store")
    }

    /// Singleton SwiftData `ModelContainer` pinned strictly to `<AppSandbox>/Library/Application Support/default.store`
    /// with `cloudKitDatabase: .none`. Avoids SwiftData's default `groupContainer: .automatic`, which redirects
    /// `default.store` into the App Group container and fails with `"The file default.store couldn't be opened."`
    /// under third-party signing (FlareStore / Feather).
    static let sharedModelContainer: ModelContainer = {
        let storeURL = sandboxStoreURL
        let primaryConfig = ModelConfiguration(
            schema: appSchema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        if let container = try? ModelContainer(for: appSchema, configurations: [primaryConfig]) {
            return container
        }

        // Safe fallback in Application Support if default.store itself is ever unreadable
        let fallbackURL = storeURL.deletingLastPathComponent().appendingPathComponent("FastDi.store")
        let fallbackConfig = ModelConfiguration(
            schema: appSchema,
            url: fallbackURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: appSchema, configurations: [fallbackConfig])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error.localizedDescription)")
        }
    }()

    /// One-time safe recovery migration: merges any `FastRecord` or `WeightRecord` rows that SwiftData's
    /// previous `.automatic` App Group container may have written into `group.07ebc045030d1934.1`
    /// back into the app sandbox store without duplicating existing records.
    @MainActor
    private static func migrateFromLegacyAppGroupStoresIfNeeded(into context: ModelContext) {
        let migrationFlagKey = "fastdi.migratedLegacyAppGroupStore.v1"
        guard !UserDefaults.standard.bool(forKey: migrationFlagKey) else { return }

        let targetPath = sandboxStoreURL.standardizedFileURL.path
        var mergedAny = false

        let existingFasts = (try? context.fetch(FetchDescriptor<FastRecord>())) ?? []
        var fastBuckets: [Int: [(start: TimeInterval, end: TimeInterval)]] = [:]
        for fast in existingFasts {
            let s = fast.startDate.timeIntervalSince1970
            let e = (fast.endDate ?? fast.startDate).timeIntervalSince1970
            let b = Int((s / 60.0).rounded(.down))
            fastBuckets[b, default: []].append((s, e))
        }

        let existingWeights = (try? context.fetch(FetchDescriptor<WeightRecord>())) ?? []
        var weightBuckets: [Int: [(ts: TimeInterval, kg: Double)]] = [:]
        for weight in existingWeights {
            let ts = weight.date.timeIntervalSince1970
            let b = Int((ts / 90.0).rounded(.down))
            weightBuckets[b, default: []].append((ts, weight.weightKg))
        }

        for groupID in SharedFastState.candidateAppGroupIDs {
            guard let containerURL = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: groupID
            ) else { continue }

            let legacyStoreURL = containerURL
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
                .appendingPathComponent("default.store")

            guard legacyStoreURL.standardizedFileURL.path != targetPath,
                  FileManager.default.fileExists(atPath: legacyStoreURL.path) else {
                continue
            }

            do {
                let legacyConfig = ModelConfiguration(
                    schema: appSchema,
                    url: legacyStoreURL,
                    allowsSave: false,
                    cloudKitDatabase: .none
                )
                let legacyContainer = try ModelContainer(for: appSchema, configurations: [legacyConfig])
                let legacyContext = ModelContext(legacyContainer)

                if let legacyFasts = try? legacyContext.fetch(FetchDescriptor<FastRecord>()) {
                    for fast in legacyFasts {
                        let s = fast.startDate.timeIntervalSince1970
                        let e = (fast.endDate ?? fast.startDate).timeIntervalSince1970
                        let bucket = Int((s / 60.0).rounded(.down))
                        var duplicate = false
                        for b in (bucket - 1)...(bucket + 1) {
                            if let entries = fastBuckets[b],
                               entries.contains(where: { abs($0.start - s) <= 60.0 && abs($0.end - e) <= 60.0 }) {
                                duplicate = true
                                break
                            }
                        }
                        if duplicate { continue }
                        fastBuckets[bucket, default: []].append((s, e))
                        context.insert(
                            FastRecord(
                                startDate: fast.startDate,
                                endDate: fast.endDate,
                                isCompleted: fast.isCompleted,
                                targetZone: fast.targetZone,
                                note: fast.note
                            )
                        )
                        mergedAny = true
                    }
                }

                if let legacyWeights = try? legacyContext.fetch(FetchDescriptor<WeightRecord>()) {
                    for weight in legacyWeights where weight.weightKg > 0 {
                        let ts = weight.date.timeIntervalSince1970
                        let bucket = Int((ts / 90.0).rounded(.down))
                        var duplicate = false
                        for b in (bucket - 1)...(bucket + 1) {
                            if let entries = weightBuckets[b],
                               entries.contains(where: {
                                   abs($0.ts - ts) <= 5.0 ||
                                   (abs($0.ts - ts) <= 90.0 && abs($0.kg - weight.weightKg) <= 0.05)
                               }) {
                                duplicate = true
                                break
                            }
                        }
                        if duplicate { continue }
                        weightBuckets[bucket, default: []].append((ts, weight.weightKg))
                        context.insert(WeightRecord(date: weight.date, weightKg: weight.weightKg))
                        mergedAny = true
                    }
                }
            } catch {
                // Inaccessible legacy App Group store — safely ignore
                continue
            }
        }

        if mergedAny {
            try? context.save()
        }
        UserDefaults.standard.set(true, forKey: migrationFlagKey)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(timerManager)
                .environment(themeManager)
                .environment(healthKitManager)
                .environment(iCloudBackupManager)
                .preferredColorScheme(.dark)
                .task {
                    // Push current active fast state to SharedFastState asynchronously (off main thread)
                    timerManager.syncWidgetSharedState(reloadTimeline: true)

                    // Yield so initial UI frame and immediate tab switches are never contended
                    await Task.yield()

                    let mainContext = Self.sharedModelContainer.mainContext

                    // Recover any records written to legacy App Group store before checking iCloud/HealthKit
                    Self.migrateFromLegacyAppGroupStoresIfNeeded(into: mainContext)

                    let didRestore = await iCloudBackupManager.configureAndCheckInitialRestore(
                        context: mainContext,
                        timerManager: timerManager,
                        themeManager: themeManager
                    )
                    // Re-sync widget state only if iCloud restore updated the active fast
                    if didRestore {
                        timerManager.syncWidgetSharedState(reloadTimeline: true)
                    }

                    healthKitManager.refreshAuthorizationStatus()
                    if healthKitManager.isAuthorizedOrConnected {
                        let result = await healthKitManager.syncAllFromAppleHealth(
                            context: mainContext
                        )
                        if result.importedWeightCount > 0 {
                            iCloudBackupManager.scheduleAutoBackup(
                                context: mainContext,
                                timerManager: timerManager,
                                themeManager: themeManager
                            )
                        }
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    let mainContext = Self.sharedModelContainer.mainContext
                    if newPhase == .active {
                        timerManager.refreshNow()
                        iCloudBackupManager.handleAppBecameActive(
                            context: mainContext,
                            timerManager: timerManager,
                            themeManager: themeManager
                        )
                        healthKitManager.refreshAuthorizationStatus()
                        if healthKitManager.isAuthorizedOrConnected {
                            Task { @MainActor in
                                let result = await healthKitManager.syncAllFromAppleHealth(
                                    context: mainContext
                                )
                                if result.importedWeightCount > 0 {
                                    iCloudBackupManager.scheduleAutoBackup(
                                        context: mainContext,
                                        timerManager: timerManager,
                                        themeManager: themeManager
                                    )
                                }
                            }
                        }
                    } else if newPhase == .background {
                        iCloudBackupManager.scheduleAutoBackup(
                            context: mainContext,
                            timerManager: timerManager,
                            themeManager: themeManager
                        )
                    }
                }
        }
        .modelContainer(Self.sharedModelContainer)
    }
}
