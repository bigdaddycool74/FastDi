import SwiftData
import SwiftUI

@main
struct FastingApp: App {
    @State private var timerManager = TimerManager()
    @State private var themeManager = ThemeManager()
    @State private var healthKitManager = HealthKitManager()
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
                .preferredColorScheme(.dark)
                .task {
                    healthKitManager.refreshAuthorizationStatus()
                    if healthKitManager.isAuthorizedOrConnected {
                        _ = await healthKitManager.syncAllFromAppleHealth(
                            context: sharedModelContainer.mainContext
                        )
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        timerManager.refreshNow()
                        healthKitManager.refreshAuthorizationStatus()
                        if healthKitManager.isAuthorizedOrConnected {
                            Task { @MainActor in
                                _ = await healthKitManager.syncAllFromAppleHealth(
                                    context: sharedModelContainer.mainContext
                                )
                            }
                        }
                    }
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
