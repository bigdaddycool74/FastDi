import SwiftData
import SwiftUI

@main
struct FastingApp: App {
    @State private var timerManager = TimerManager()
    @State private var themeManager = ThemeManager()
    @State private var healthKitManager = HealthKitManager()
    @State private var iCloudBackupManager = ICloudBackupManager()
    @Environment(\.scenePhase) private var scenePhase

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            FastRecord.self,
            WeightRecord.self
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            allowsSave: true
        )
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error.localizedDescription)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(timerManager)
                .environment(themeManager)
                .environment(healthKitManager)
                .environment(iCloudBackupManager)
                .preferredColorScheme(.dark)
                .task {
                    // Always push current active fast state to SharedFastState (App Group + iCloud KVS) and reload widget timelines on launch
                    timerManager.syncWidgetSharedState(reloadTimeline: true)

                    await iCloudBackupManager.configureAndCheckInitialRestore(
                        context: sharedModelContainer.mainContext,
                        timerManager: timerManager,
                        themeManager: themeManager
                    )
                    // Re-sync widget state in case iCloud restore updated the active fast
                    timerManager.syncWidgetSharedState(reloadTimeline: true)

                    healthKitManager.refreshAuthorizationStatus()
                    if healthKitManager.isAuthorizedOrConnected {
                        let result = await healthKitManager.syncAllFromAppleHealth(
                            context: sharedModelContainer.mainContext
                        )
                        if result.importedWeightCount > 0 {
                            iCloudBackupManager.scheduleAutoBackup(
                                context: sharedModelContainer.mainContext,
                                timerManager: timerManager,
                                themeManager: themeManager
                            )
                        }
                    }
                }
                .onAppear {
                    timerManager.syncWidgetSharedState(reloadTimeline: true)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        timerManager.refreshNow()
                        iCloudBackupManager.handleAppBecameActive(
                            context: sharedModelContainer.mainContext,
                            timerManager: timerManager,
                            themeManager: themeManager
                        )
                        healthKitManager.refreshAuthorizationStatus()
                        if healthKitManager.isAuthorizedOrConnected {
                            Task { @MainActor in
                                let result = await healthKitManager.syncAllFromAppleHealth(
                                    context: sharedModelContainer.mainContext
                                )
                                if result.importedWeightCount > 0 {
                                    iCloudBackupManager.scheduleAutoBackup(
                                        context: sharedModelContainer.mainContext,
                                        timerManager: timerManager,
                                        themeManager: themeManager
                                    )
                                }
                            }
                        }
                    } else if newPhase == .background {
                        iCloudBackupManager.scheduleAutoBackup(
                            context: sharedModelContainer.mainContext,
                            timerManager: timerManager,
                            themeManager: themeManager
                        )
                    }
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
