import Foundation
import Observation
import SwiftUI
import UserNotifications

/// 9 AMOLED True Black (#000000) accent theme presets arranged in a 3x3 swatch grid.
enum AppThemePalette: String, CaseIterable, Codable, Identifiable {
    case sapphireBlue = "Sapphire Blue"
    case emeraldGreen = "Emerald Green"
    case neonViolet = "Neon Violet"
    case vividCoral = "Vivid Coral"
    case electricCyan = "Electric Cyan"
    case deepTeal = "Deep Teal"
    case solarAmber = "Solar Amber"
    case bloodOrange = "Blood Orange"
    case sandWarmStone = "Sand Warm Stone"

    var id: String { rawValue }

    var displaySubtitle: String {
        "OLED Midnight • \(rawValue)"
    }

    var hexPreview: String {
        switch self {
        case .sapphireBlue: return "#3B82F6"
        case .emeraldGreen: return "#10B981"
        case .neonViolet: return "#A855F7"
        case .vividCoral: return "#F43F5E"
        case .electricCyan: return "#06B6D4"
        case .deepTeal: return "#14B8A6"
        case .solarAmber: return "#F59E0B"
        case .bloodOrange: return "#F97316"
        case .sandWarmStone: return "#C27D56"
        }
    }

    /// Pure AMOLED True Black (#000000) canvas across all 9 presets.
    var backgroundColor: Color {
        Color(red: 0.0, green: 0.0, blue: 0.0) // #000000
    }

    /// Elevated dark card surface (#121316).
    var cardBackgroundColor: Color {
        Color(red: 0.071, green: 0.075, blue: 0.086) // #121316
    }

    /// Secondary grouped surface color (#1C1C1F).
    var secondarySurfaceColor: Color {
        Color(red: 0.110, green: 0.110, blue: 0.122) // #1C1C1F
    }

    /// Subtle stroke color for card borders.
    var borderColor: Color {
        Color.white.opacity(0.09)
    }

    /// Primary accent color for rings, buttons, and highlights.
    var accentColor: Color {
        switch self {
        case .sapphireBlue:
            return Color(red: 0.30, green: 0.55, blue: 0.97) // #4D8DF7 / #3B82F6
        case .emeraldGreen:
            return Color(red: 0.06, green: 0.73, blue: 0.51) // #10B981
        case .neonViolet:
            return Color(red: 0.82, green: 0.36, blue: 0.98) // #A855F7 / #D15CFF
        case .vividCoral:
            return Color(red: 0.96, green: 0.25, blue: 0.37) // #F43F5E
        case .electricCyan:
            return Color(red: 0.02, green: 0.71, blue: 0.83) // #06B6D4
        case .deepTeal:
            return Color(red: 0.08, green: 0.72, blue: 0.65) // #14B8A6
        case .solarAmber:
            return Color(red: 0.96, green: 0.62, blue: 0.04) // #F59E0B
        case .bloodOrange:
            return Color(red: 0.98, green: 0.45, blue: 0.09) // #F97316
        case .sandWarmStone:
            return Color(red: 0.76, green: 0.49, blue: 0.34) // #C27D56 / Warm Stone
        }
    }

    /// Secondary companion color for gradients.
    var secondaryAccentColor: Color {
        switch self {
        case .sapphireBlue:
            return Color(red: 0.15, green: 0.39, blue: 0.92)
        case .emeraldGreen:
            return Color(red: 0.02, green: 0.59, blue: 0.41)
        case .neonViolet:
            return Color(red: 0.58, green: 0.20, blue: 0.92)
        case .vividCoral:
            return Color(red: 1.00, green: 0.48, blue: 0.36)
        case .electricCyan:
            return Color(red: 0.05, green: 0.52, blue: 0.78)
        case .deepTeal:
            return Color(red: 0.05, green: 0.55, blue: 0.50)
        case .solarAmber:
            return Color(red: 0.98, green: 0.45, blue: 0.09)
        case .bloodOrange:
            return Color(red: 0.94, green: 0.27, blue: 0.27)
        case .sandWarmStone:
            return Color(red: 0.62, green: 0.36, blue: 0.22)
        }
    }

    var primaryTextColor: Color {
        Color.white
    }

    var secondaryTextColor: Color {
        Color.white.opacity(0.66)
    }
}

@Observable
final class ThemeManager {
    private enum StorageKeys {
        static let selectedPalette = "fasting.selectedPalette"
        static let weightUnit = "fasting.weightUnit"
        static let goalWeightKg = "fasting.goalWeightKg"
        static let syncHealthKitAutomatically = "fasting.syncHealthKitAutomatically"
        static let zoneMilestoneAlertsEnabled = "fasting.zoneMilestoneAlertsEnabled"
        static let fatBurningAlert12hEnabled = "fasting.fatBurningAlert12hEnabled"
        static let ketosisAlert18hEnabled = "fasting.ketosisAlert18hEnabled"
    }

    private let defaults: UserDefaults

    /// Currently active AMOLED theme preset (defaults to `.vividCoral`).
    var currentTheme: AppThemePalette {
        didSet {
            defaults.set(currentTheme.rawValue, forKey: StorageKeys.selectedPalette)
        }
    }

    /// Alias for `currentTheme` maintaining backward compatibility across views.
    var selectedPalette: AppThemePalette {
        get { currentTheme }
        set { currentTheme = newValue }
    }

    /// Preferred display unit (`kg` or `lbs`) across Weight and Settings tabs.
    var weightUnit: WeightUnit {
        didSet {
            defaults.set(weightUnit.rawValue, forKey: StorageKeys.weightUnit)
        }
    }

    /// Optional user target weight stored in kilograms.
    var goalWeightKg: Double {
        didSet {
            defaults.set(goalWeightKg, forKey: StorageKeys.goalWeightKg)
        }
    }

    /// Whether newly logged weight entries should automatically be written to Apple Health.
    var syncHealthKitAutomatically: Bool {
        didSet {
            defaults.set(syncHealthKitAutomatically, forKey: StorageKeys.syncHealthKitAutomatically)
        }
    }

    /// Master toggle for local UNUserNotificationCenter zone milestone notifications.
    var zoneMilestoneAlertsEnabled: Bool {
        didSet {
            defaults.set(zoneMilestoneAlertsEnabled, forKey: StorageKeys.zoneMilestoneAlertsEnabled)
        }
    }

    /// Sub-toggle for 12-hour Fat Burning milestone notification.
    var fatBurningAlert12hEnabled: Bool {
        didSet {
            defaults.set(fatBurningAlert12hEnabled, forKey: StorageKeys.fatBurningAlert12hEnabled)
        }
    }

    /// Sub-toggle for 18-hour Ketosis milestone notification.
    var ketosisAlert18hEnabled: Bool {
        didSet {
            defaults.set(ketosisAlert18hEnabled, forKey: StorageKeys.ketosisAlert18hEnabled)
        }
    }

    /// Tracks current local notification authorization state.
    private(set) var notificationPermissionGranted: Bool = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawPalette = defaults.string(forKey: StorageKeys.selectedPalette),
           let palette = AppThemePalette(rawValue: rawPalette) {
            self.currentTheme = palette
        } else {
            self.currentTheme = .vividCoral
        }

        if let rawUnit = defaults.string(forKey: StorageKeys.weightUnit),
           let unit = WeightUnit(rawValue: rawUnit) {
            self.weightUnit = unit
        } else {
            self.weightUnit = .kg
        }

        let storedGoal = defaults.double(forKey: StorageKeys.goalWeightKg)
        self.goalWeightKg = storedGoal > 0 ? storedGoal : 70.0

        if defaults.object(forKey: StorageKeys.syncHealthKitAutomatically) != nil {
            self.syncHealthKitAutomatically = defaults.bool(forKey: StorageKeys.syncHealthKitAutomatically)
        } else {
            self.syncHealthKitAutomatically = true
        }

        if defaults.object(forKey: StorageKeys.zoneMilestoneAlertsEnabled) != nil {
            self.zoneMilestoneAlertsEnabled = defaults.bool(forKey: StorageKeys.zoneMilestoneAlertsEnabled)
        } else {
            self.zoneMilestoneAlertsEnabled = true
        }

        if defaults.object(forKey: StorageKeys.fatBurningAlert12hEnabled) != nil {
            self.fatBurningAlert12hEnabled = defaults.bool(forKey: StorageKeys.fatBurningAlert12hEnabled)
        } else {
            self.fatBurningAlert12hEnabled = true
        }

        if defaults.object(forKey: StorageKeys.ketosisAlert18hEnabled) != nil {
            self.ketosisAlert18hEnabled = defaults.bool(forKey: StorageKeys.ketosisAlert18hEnabled)
        } else {
            self.ketosisAlert18hEnabled = true
        }
    }

    // MARK: - Local Notification Permission & Scheduling

    @MainActor
    func requestNotificationPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            self.notificationPermissionGranted = granted
            return granted
        } catch {
            self.notificationPermissionGranted = false
            return false
        }
    }

    func syncMilestoneNotifications(activeFastStartDate: Date?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [
            "fasting.milestone.12h",
            "fasting.milestone.18h"
        ])

        guard zoneMilestoneAlertsEnabled, let startDate = activeFastStartDate else { return }

        if fatBurningAlert12hEnabled {
            let fireDate = startDate.addingTimeInterval(12 * 3600)
            let delay = fireDate.timeIntervalSinceNow
            if delay > 1 {
                let content = UNMutableNotificationContent()
                content.title = "Fat Burning Zone Reached (12h)"
                content.body = "Your body is shifting to lipolysis and ketone production."
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
                let req = UNNotificationRequest(identifier: "fasting.milestone.12h", content: content, trigger: trigger)
                center.add(req)
            }
        }

        if ketosisAlert18hEnabled {
            let fireDate = startDate.addingTimeInterval(18 * 3600)
            let delay = fireDate.timeIntervalSinceNow
            if delay > 1 {
                let content = UNMutableNotificationContent()
                content.title = "Ketosis Zone Reached (18h+)"
                content.body = "Deep ketone utilization is active!"
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
                let req = UNNotificationRequest(identifier: "fasting.milestone.18h", content: content, trigger: trigger)
                center.add(req)
            }
        }
    }

    // MARK: - Convenience Accessors

    var backgroundColor: Color { currentTheme.backgroundColor }
    var cardBackgroundColor: Color { currentTheme.cardBackgroundColor }
    var secondarySurfaceColor: Color { currentTheme.secondarySurfaceColor }
    var borderColor: Color { currentTheme.borderColor }
    var accentColor: Color { currentTheme.accentColor }
    var secondaryAccentColor: Color { currentTheme.secondaryAccentColor }
    var primaryTextColor: Color { currentTheme.primaryTextColor }
    var secondaryTextColor: Color { currentTheme.secondaryTextColor }

    var ringGradient: AngularGradient {
        AngularGradient(
            gradient: Gradient(colors: [
                currentTheme.accentColor,
                currentTheme.secondaryAccentColor,
                currentTheme.accentColor
            ]),
            center: .center,
            startAngle: .degrees(-90),
            endAngle: .degrees(270)
        )
    }
}
