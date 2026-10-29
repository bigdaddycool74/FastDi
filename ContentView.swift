import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case timer
    case weight
    case history
    case settings
}

struct ContentView: View {
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(HealthKitManager.self) private var healthKitManager

    @State private var selectedTab: AppTab = .timer

    var body: some View {
        TabView(selection: $selectedTab) {
            TimerView()
                .tabItem {
                    Label(
                        timerManager.isFasting ? "Fasting" : "Timer",
                        systemImage: timerManager.isFasting ? "flame.fill" : "timer"
                    )
                }
                .tag(AppTab.timer)

            WeightView()
                .tabItem {
                    Label("Weight", systemImage: "scalemass.fill")
                }
                .tag(AppTab.weight)

            HistoryView()
                .tabItem {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
                .tag(AppTab.history)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "slider.horizontal.3")
                }
                .tag(AppTab.settings)
        }
        .tint(themeManager.accentColor)
        .background(themeManager.backgroundColor.ignoresSafeArea())
        .toolbarBackground(themeManager.cardBackgroundColor, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
    }
}

#if DEBUG
#Preview {
    ContentView()
        .environment(TimerManager())
        .environment(ThemeManager())
        .environment(HealthKitManager())
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
