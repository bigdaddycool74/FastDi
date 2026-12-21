import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case appearance
    case unitsAndFasting
    case notifications
    case appleHealth
    case iCloudBackup
    case dataAndPrivacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "Appearance & Theme"
        case .unitsAndFasting: return "Units & Fasting Defaults"
        case .notifications: return "Milestone Notifications"
        case .appleHealth: return "Apple Health & Watch"
        case .iCloudBackup: return "iCloud Backup & Restore"
        case .dataAndPrivacy: return "Data Storage & Privacy"
        }
    }

    var systemIcon: String {
        switch self {
        case .appearance: return "paintbrush.pointed.fill"
        case .unitsAndFasting: return "slider.horizontal.3"
        case .notifications: return "bell.badge.fill"
        case .appleHealth: return "heart.fill"
        case .iCloudBackup: return "icloud.and.arrow.up.fill"
        case .dataAndPrivacy: return "externaldrive.fill.badge.checkmark"
        }
    }
}

struct SettingsView: View {
    enum CSVImportKind: String, Identifiable {
        case fasts
        case weights

        var id: String { rawValue }
    }

    private struct InlineImportFeedback {
        let isError: Bool
        let headline: String
        let detail: String
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(HealthKitManager.self) private var healthKitManager
    @Environment(ICloudBackupManager.self) private var iCloudBackupManager

    /// Passed newest-first from `ContentView` to avoid redundant SQLite queries on tab switches.
    var fastRecords: [FastRecord] = []
    var weightRecords: [WeightRecord] = []

    @State private var showingResetConfirmation = false
    @State private var activeCSVImportKind: CSVImportKind?
    @State private var exportedCSVFile: ExportedCSVFile?
    @State private var importAlertTitle = ""
    @State private var importAlertMessage = ""
    @State private var showingImportAlert = false
    @State private var inlineImportFeedback: InlineImportFeedback?
    @State private var toastMessage: String?
    @State private var toastIsError: Bool = false

    private let swatchColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 22),
        count: 3
    )

    var body: some View {
        @Bindable var bindableTheme = themeManager
        @Bindable var bindableICloud = iCloudBackupManager

        NavigationStack {
            ZStack(alignment: .top) {
                themeManager.backgroundColor
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Large Title Header (matching Prayer & Qibla Settings hub)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Settings")
                                .font(.system(size: 32, weight: .bold))
                                .foregroundStyle(themeManager.primaryTextColor)

                            Text("Tap a category to configure")
                                .font(.subheadline)
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }
                        .padding(.top, 8)
                        .padding(.bottom, 8)

                        // Grouped Category Cards
                        ForEach(SettingsCategory.allCases) { category in
                            NavigationLink(value: category) {
                                settingsCategoryRow(for: category)
                            }
                            .buttonStyle(.plain)
                        }

                        // Minimal Centered Version Footer
                        aboutFooterSection
                            .padding(.top, 18)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 36)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsCategory.self) { category in
                destinationView(
                    for: category,
                    bindableTheme: $bindableTheme,
                    bindableICloud: $bindableICloud
                )
            }
        }
    }

    // MARK: - Root Category Hub Row & Dynamic Subtitles

    private func settingsCategoryRow(for category: SettingsCategory) -> some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(themeManager.accentColor.opacity(0.16))
                    .frame(width: 44, height: 44)

                Image(systemName: category.systemIcon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(themeManager.accentColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(category.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(themeManager.primaryTextColor)
                    .multilineTextAlignment(.leading)

                Text(categorySubtitle(for: category))
                    .font(.subheadline)
                    .foregroundStyle(themeManager.secondaryTextColor)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(themeManager.secondaryTextColor.opacity(0.65))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    private func categorySubtitle(for category: SettingsCategory) -> String {
        switch category {
        case .appearance:
            return themeManager.currentTheme.displaySubtitle

        case .unitsAndFasting:
            let unitText = themeManager.weightUnit.rawValue.uppercased()
            let protocolText: String
            if timerManager.isFlexiMode {
                protocolText = "Flexi (Open-ended)"
            } else if let match = Self.standardFastingOptions.first(where: { $0.id == timerManager.selectedPresetId }) {
                protocolText = match.title
            } else {
                protocolText = timerManager.badgeLabel
            }
            return "\(unitText) • \(protocolText)"

        case .notifications:
            guard themeManager.zoneMilestoneAlertsEnabled else {
                return "Off"
            }
            switch (themeManager.fatBurningAlert12hEnabled, themeManager.ketosisAlert18hEnabled) {
            case (true, true): return "On • 12h & 18h alerts"
            case (true, false): return "On • 12h Fat Burning alert"
            case (false, true): return "On • 18h Ketosis alert"
            case (false, false): return "On • No sub-alerts active"
            }

        case .appleHealth:
            if healthKitManager.isAuthorizedOrConnected {
                let kcal = Int(healthKitManager.todayActiveEnergyKcal.rounded())
                return "Connected • \(kcal) kcal today"
            }
            return "Not Connected • Tap to authorize"

        case .iCloudBackup:
            if iCloudBackupManager.hasCloudBackup || iCloudBackupManager.lastBackupDate != nil {
                return "Synced • \(iCloudBackupManager.formattedQuotaUsage)"
            }
            return "Ready • Auto-backup \(iCloudBackupManager.isAutoBackupEnabled ? "On" : "Off")"

        case .dataAndPrivacy:
            return "\(fastRecords.count) fasts • \(weightRecords.count) weights • CSV & Reset"
        }
    }

    // MARK: - Category Destination Routing & Shared Detail Shell

    @ViewBuilder
    private func destinationView(
        for category: SettingsCategory,
        bindableTheme: Bindable<ThemeManager>,
        bindableICloud: Bindable<ICloudBackupManager>
    ) -> some View {
        switch category {
        case .appearance:
            categoryDetailContainer(title: category.title) {
                appearanceThemeDetailSection
            }

        case .unitsAndFasting:
            categoryDetailContainer(title: category.title) {
                unitsAndFastingDefaultsSection(bindableTheme: bindableTheme)
            }

        case .notifications:
            categoryDetailContainer(title: category.title) {
                milestoneNotificationsSection(bindableTheme: bindableTheme)
            }

        case .appleHealth:
            categoryDetailContainer(title: category.title) {
                appleHealthSection(bindableTheme: bindableTheme)
            }

        case .iCloudBackup:
            categoryDetailContainer(title: category.title) {
                iCloudBackupAndRestoreSection(bindableICloud: bindableICloud)
            }

        case .dataAndPrivacy:
            let dataSummary = LocalDataSummary(
                fastRecords: fastRecords,
                weightRecords: weightRecords,
                hasActiveFast: timerManager.isFasting
            )
            categoryDetailContainer(title: category.title) {
                dataStorageAndPrivacySection(summary: dataSummary)
            }
            .confirmationDialog(
                "Reset All Local Data?",
                isPresented: $showingResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete All Local Data", role: .destructive) {
                    resetAllLocalSwiftData()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(dataSummary.resetConfirmationMessage)
            }
            .sheet(item: $activeCSVImportKind) { importKind in
                InMemoryDocumentPicker(
                    allowedContentTypes: [
                        .commaSeparatedText,
                        .plainText,
                        .text,
                        .delimitedText,
                        .json,
                        .data,
                        .item,
                        .content
                    ]
                ) { result in
                    handleInMemoryCSVImport(kind: importKind, result: result)
                }
                .ignoresSafeArea()
            }
            .sheet(item: $exportedCSVFile) { file in
                ActivityShareSheet(activityItems: [file.url])
            }
            .alert(importAlertTitle, isPresented: $showingImportAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importAlertMessage)
            }
        }
    }

    private func categoryDetailContainer<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack(alignment: .top) {
            themeManager.backgroundColor
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 36)
            }

            if let toastMessage {
                toastBanner(message: toastMessage)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(30)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(themeManager.backgroundColor, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    // MARK: - 1. Appearance & Theme Detail Section (Inline 3x3 Donut Swatch Grid)

    private var appearanceThemeDetailSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Active Theme Summary Card
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(themeManager.accentColor)
                        .frame(width: 34, height: 34)

                    Circle()
                        .fill(themeManager.cardBackgroundColor)
                        .frame(width: 16, height: 16)

                    Circle()
                        .fill(themeManager.accentColor)
                        .frame(width: 10, height: 10)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(themeManager.currentTheme.rawValue)
                        .font(.headline)
                        .foregroundStyle(themeManager.primaryTextColor)

                    Text(themeManager.currentTheme.displaySubtitle)
                        .font(.caption)
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Spacer()
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )

            // 3x3 AMOLED Accent Swatch Picker Card
            VStack(alignment: .leading, spacing: 20) {
                Text("ACCENT PALETTE")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(themeManager.secondaryTextColor)

                LazyVGrid(columns: swatchColumns, spacing: 22) {
                    ForEach(AppThemePalette.allCases) { palette in
                        let isSelected = themeManager.currentTheme == palette

                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                themeManager.currentTheme = palette
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            VStack(spacing: 8) {
                                ZStack {
                                    // Thick Outer Donut Ring
                                    Circle()
                                        .fill(palette.accentColor)
                                        .frame(width: 68, height: 68)

                                    // Dark Inner Center Cutout
                                    Circle()
                                        .fill(themeManager.cardBackgroundColor)
                                        .frame(width: 34, height: 34)

                                    // Concentric Inner Circle when Selected
                                    if isSelected {
                                        Circle()
                                            .fill(palette.accentColor)
                                            .frame(width: 28, height: 28)
                                    }
                                }
                                .frame(width: 72, height: 72)

                                Text(palette.rawValue)
                                    .font(.caption2.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? themeManager.primaryTextColor : themeManager.secondaryTextColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(palette.rawValue)
                    }
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - 2. Units & Fasting Defaults

    private static let standardFastingOptions: [(id: String, title: String, subtitle: String, preset: FastingPreset?)] = [
        ("Flexi", "Flexi (Open-ended)", "Counts upward along 0–24h milestones without a deadline", nil),
        ("16:8", "16:8 LeanGains", "16h fast • 8h feeding window (Fat Burning)", FastingPreset.presets.first { $0.id == "16:8" }),
        ("18:6", "18:6 Ketogenic", "18h fast • 6h feeding window (Ketosis)", FastingPreset.presets.first { $0.id == "18:6" }),
        ("24:0", "OMAD (24h)", "24h one meal a day • Deep Ketosis & Autophagy", FastingPreset.presets.first { $0.id == "24:0" })
    ]

    private func unitsAndFastingDefaultsSection(bindableTheme: Bindable<ThemeManager>) -> some View {
        let standardOptions = Self.standardFastingOptions

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "UNITS & FASTING DEFAULTS", icon: "slider.horizontal.3")

            VStack(spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Weight Unit")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text("Used across Weight logs, charts, and Timer quick-log")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Spacer()

                    Picker("Weight Unit", selection: bindableTheme.weightUnit) {
                        ForEach(WeightUnit.allCases) { unit in
                            Text(unit.rawValue.uppercased()).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 125)
                }

                Divider()
                    .overlay(themeManager.borderColor)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Default Fasting Protocol")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(themeManager.primaryTextColor)

                    ForEach(standardOptions, id: \.id) { option in
                        let isSelected: Bool = {
                            if option.id == "Flexi" {
                                return timerManager.isFlexiMode
                            }
                            return !timerManager.isFlexiMode && timerManager.selectedPresetId == option.id
                        }()

                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                if let preset = option.preset {
                                    timerManager.applyPreset(preset)
                                } else {
                                    timerManager.enableFlexiMode()
                                }
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(themeManager.primaryTextColor)
                                    Text(option.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(themeManager.secondaryTextColor)
                                }

                                Spacer()

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.body.weight(.bold))
                                        .foregroundStyle(themeManager.accentColor)
                                } else {
                                    Image(systemName: "circle")
                                        .font(.body)
                                        .foregroundStyle(themeManager.secondaryTextColor.opacity(0.4))
                                }
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? themeManager.secondarySurfaceColor : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - 3. Milestone Notifications (UNUserNotificationCenter)

    private func milestoneNotificationsSection(bindableTheme: Bindable<ThemeManager>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "MILESTONE NOTIFICATIONS", icon: "bell.badge.fill")

            VStack(spacing: 14) {
                Toggle(isOn: bindableTheme.zoneMilestoneAlertsEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Zone Milestone Alerts")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text("Receive local notifications when entering key metabolic stages")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                }
                .tint(themeManager.accentColor)
                .onChange(of: themeManager.zoneMilestoneAlertsEnabled) { _, enabled in
                    if enabled {
                        Task {
                            let granted = await themeManager.requestNotificationPermission()
                            themeManager.syncMilestoneNotifications(
                                activeFastStartDate: timerManager.activeFastStartDate
                            )
                            if granted {
                                triggerToast("Zone Milestone Alerts enabled")
                            }
                        }
                    } else {
                        themeManager.syncMilestoneNotifications(activeFastStartDate: nil)
                    }
                }

                if themeManager.zoneMilestoneAlertsEnabled {
                    Divider()
                        .overlay(themeManager.borderColor)

                    Toggle(isOn: bindableTheme.fatBurningAlert12hEnabled) {
                        HStack(spacing: 10) {
                            Image(systemName: "flame.fill")
                                .font(.subheadline)
                                .foregroundStyle(Color(red: 1.00, green: 0.58, blue: 0.24))
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Fat Burning (12h alert)")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Text("Notifies at 12 hours when lipolysis accelerates")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                            }
                        }
                    }
                    .tint(themeManager.accentColor)
                    .onChange(of: themeManager.fatBurningAlert12hEnabled) { _, _ in
                        themeManager.syncMilestoneNotifications(
                            activeFastStartDate: timerManager.activeFastStartDate
                        )
                    }

                    Toggle(isOn: bindableTheme.ketosisAlert18hEnabled) {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.subheadline)
                                .foregroundStyle(Color(red: 0.98, green: 0.35, blue: 0.43))
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ketosis (18h alert)")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Text("Notifies at 18 hours when deep ketosis begins")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                            }
                        }
                    }
                    .tint(themeManager.accentColor)
                    .onChange(of: themeManager.ketosisAlert18hEnabled) { _, _ in
                        themeManager.syncMilestoneNotifications(
                            activeFastStartDate: timerManager.activeFastStartDate
                        )
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - 3B. Apple Health & Apple Watch Two-Way Sync Section

    private func appleHealthSection(bindableTheme: Bindable<ThemeManager>) -> some View {
        let isConnected = healthKitManager.isAuthorizedOrConnected
        let todayKcal = Int(healthKitManager.todayActiveEnergyKcal.rounded())
        let workoutCount = healthKitManager.recentWorkouts.count

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "APPLE HEALTH & APPLE WATCH", icon: "heart.text.square.fill")

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.pink.opacity(0.16))
                            .frame(width: 38, height: 38)
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Health Two-Way Sync")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text(isConnected ? "Body Mass (read/write), Active Energy & Workouts" : "Connect to sync weight & Apple Watch activity")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        Circle()
                            .fill(isConnected ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(isConnected ? "Connected" : "Not Connected")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(isConnected ? Color.green : Color.orange)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill((isConnected ? Color.green : Color.orange).opacity(0.14))
                    )
                }

                // Live Activity & Last Sync Metrics Row
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.orange)
                        Text("Today: \(todayKcal) kcal")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(themeManager.primaryTextColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(themeManager.secondarySurfaceColor)
                    )

                    HStack(spacing: 6) {
                        Image(systemName: "applewatch")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.pink)
                        Text("Workouts (14d): \(workoutCount)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(themeManager.primaryTextColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(themeManager.secondarySurfaceColor)
                    )

                    Spacer()
                }

                if let lastSync = healthKitManager.lastSyncDate {
                    Text("Last synced: \(lastSync.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Text(healthKitManager.statusMessage)
                    .font(.caption)
                    .foregroundStyle(themeManager.secondaryTextColor)
                    .fixedSize(horizontal: false, vertical: true)

                if let errorMsg = healthKitManager.lastErrorMessage {
                    Text(errorMsg)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()
                    .overlay(themeManager.borderColor)

                // Auto-write logged weights to Apple Health toggle
                HStack(spacing: 12) {
                    Image(systemName: "arrow.up.heart.fill")
                        .font(.body)
                        .foregroundStyle(.pink)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Write Logged Weights to Apple Health")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text("Automatically save new or edited weight entries to HealthKit")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Spacer()

                    Toggle("", isOn: bindableTheme.syncHealthKitAutomatically)
                        .labelsHidden()
                        .tint(themeManager.accentColor)
                }

                Divider()
                    .overlay(themeManager.borderColor)

                // Connect / Authorize + Manual Sync Now Buttons
                HStack(spacing: 10) {
                    Button {
                        Task {
                            let granted = await healthKitManager.requestAuthorization()
                            if granted {
                                let result = await healthKitManager.syncAllFromAppleHealth(context: modelContext)
                                triggerToast("Apple Health authorized • Imported \(result.importedWeightCount) weight\(result.importedWeightCount == 1 ? "" : "s")")
                            } else {
                                triggerToast(healthKitManager.lastErrorMessage ?? "Could not authorize Apple Health", isError: true)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isConnected ? "checkmark.seal.fill" : "heart.circle.fill")
                                .font(.subheadline.weight(.bold))
                            Text(isConnected ? "Re-Authorize" : "Connect Apple Health")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isConnected ? themeManager.secondarySurfaceColor : Color.pink)
                        )
                        .foregroundStyle(isConnected ? themeManager.primaryTextColor : Color.white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task {
                            let result = await healthKitManager.syncAllFromAppleHealth(context: modelContext)
                            if let err = healthKitManager.lastErrorMessage {
                                triggerToast(err, isError: true)
                            } else if result.importedWeightCount > 0 {
                                triggerToast("Synced: +\(result.importedWeightCount) weight\(result.importedWeightCount == 1 ? "" : "s") • \(Int(result.todayActiveEnergyKcal.rounded())) kcal")
                            } else {
                                triggerToast("Synced Apple Health • \(Int(result.todayActiveEnergyKcal.rounded())) kcal • \(result.workoutsCount) workouts")
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if healthKitManager.isSyncing {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.black)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.caption.weight(.bold))
                            }
                            Text(healthKitManager.isSyncing ? "Syncing..." : "Sync Now")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(themeManager.accentColor)
                        )
                        .foregroundStyle(Color.black)
                    }
                    .buttonStyle(.plain)
                    .disabled(healthKitManager.isSyncing)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - 3C. iCloud Key-Value Store Backup & Restore Section

    private func iCloudBackupAndRestoreSection(bindableICloud: Bindable<ICloudBackupManager>) -> some View {
        let hasBackup = iCloudBackupManager.hasCloudBackup || iCloudBackupManager.lastBackupDate != nil
        let usageFraction = iCloudBackupManager.quotaUsageFraction

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "ICLOUD BACKUP & RESTORE", icon: "icloud.and.arrow.up.fill")

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.cyan.opacity(0.16))
                            .frame(width: 38, height: 38)
                        Image(systemName: hasBackup ? "checkmark.icloud.fill" : "icloud.fill")
                            .foregroundStyle(.cyan)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("iCloud Key-Value Backup")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text("Fasts, weight logs, active timer & settings")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        Circle()
                            .fill(hasBackup ? Color.green : Color.cyan)
                            .frame(width: 7, height: 7)
                        Text(hasBackup ? "Synced" : "Ready")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(hasBackup ? Color.green : Color.cyan)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill((hasBackup ? Color.green : Color.cyan).opacity(0.14))
                    )
                }

                // Payload Size & Quota Indicator Bar (e.g. X KB / 1,024 KB used)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: "externaldrive.fill.badge.icloud")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.cyan)
                            Text(iCloudBackupManager.formattedQuotaUsage)
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(themeManager.primaryTextColor)
                        }

                        Spacer()

                        if let savings = iCloudBackupManager.compressionSavingsLabel {
                            Text(savings)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.cyan)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(Color.cyan.opacity(0.14))
                                )
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(themeManager.secondarySurfaceColor)
                                .frame(height: 6)

                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [.cyan, themeManager.accentColor],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(
                                    width: max(iCloudBackupManager.compressedPayloadBytes > 0 ? 10 : 0, geo.size.width * usageFraction),
                                    height: 6
                                )
                        }
                    }
                    .frame(height: 6)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(themeManager.secondarySurfaceColor.opacity(0.65))
                )

                // Cloud Snapshot Counts & Timestamp
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(themeManager.accentColor)
                        Text("Cloud Fasts: \(iCloudBackupManager.cloudFastsCount)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(themeManager.primaryTextColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(themeManager.secondarySurfaceColor)
                    )

                    HStack(spacing: 6) {
                        Image(systemName: "scalemass.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.cyan)
                        Text("Cloud Weights: \(iCloudBackupManager.cloudWeightsCount)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(themeManager.primaryTextColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(themeManager.secondarySurfaceColor)
                    )

                    Spacer()
                }

                if let lastBackup = iCloudBackupManager.lastBackupDate {
                    Text("Last iCloud backup: \(lastBackup.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(themeManager.secondaryTextColor)
                } else {
                    Text("No iCloud snapshot saved yet • Tap 'Back Up Now' below")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Text(iCloudBackupManager.statusMessage)
                    .font(.caption)
                    .foregroundStyle(themeManager.secondaryTextColor)
                    .fixedSize(horizontal: false, vertical: true)

                if let err = iCloudBackupManager.lastErrorMessage {
                    Text(err)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()
                    .overlay(themeManager.borderColor)

                // Automatic iCloud Backup Toggle
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.2.circlepath.icloud.fill")
                        .font(.body)
                        .foregroundStyle(.cyan)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Automatic iCloud Backup")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text("Auto-save compressed snapshot when fasts, weights, or settings change")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Spacer()

                    Toggle("", isOn: bindableICloud.isAutoBackupEnabled)
                        .labelsHidden()
                        .tint(themeManager.accentColor)
                }

                Divider()
                    .overlay(themeManager.borderColor)

                // Manual Action Buttons: "Back Up Now" & "Restore from iCloud"
                HStack(spacing: 10) {
                    Button {
                        let ok = iCloudBackupManager.performBackupNow(
                            context: modelContext,
                            timerManager: timerManager,
                            themeManager: themeManager,
                            isAutomatic: false
                        )
                        if ok {
                            triggerToast("Backed up to iCloud (\(iCloudBackupManager.formattedQuotaUsage))")
                        } else {
                            triggerToast(iCloudBackupManager.lastErrorMessage ?? "iCloud backup failed", isError: true)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if iCloudBackupManager.isBusy {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.black)
                            } else {
                                Image(systemName: "icloud.and.arrow.up.fill")
                                    .font(.caption.weight(.bold))
                            }
                            Text("Back Up Now")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(themeManager.accentColor)
                        )
                        .foregroundStyle(Color.black)
                    }
                    .buttonStyle(.plain)
                    .disabled(iCloudBackupManager.isBusy)

                    Button {
                        let outcome = iCloudBackupManager.restoreFromICloud(
                            context: modelContext,
                            timerManager: timerManager,
                            themeManager: themeManager,
                            overwriteSettings: true
                        )
                        if outcome.success {
                            triggerToast(outcome.message)
                        } else {
                            triggerToast(outcome.message, isError: true)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "icloud.and.arrow.down.fill")
                                .font(.caption.weight(.bold))
                            Text("Restore from iCloud")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(themeManager.secondarySurfaceColor)
                        )
                        .foregroundStyle(themeManager.primaryTextColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(iCloudBackupManager.isBusy)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - 4. Data Storage & Privacy (Standalone Local-First SwiftData)

    private func dataStorageAndPrivacySection(summary: LocalDataSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "DATA STORAGE & PRIVACY", icon: "externaldrive.fill.badge.checkmark")

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(themeManager.accentColor.opacity(0.16))
                            .frame(width: 38, height: 38)
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundStyle(themeManager.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("On-Device SwiftData")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text("Standalone mode (\(healthKitManager.isStandalone ? "Active" : "Standard"))")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.green)
                        Text(healthKitManager.storageModeLabel)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.green)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color.green.opacity(0.14))
                    )
                }

                // Compact Stored Record Inventory (Clear counts before export/reset)
                HStack(spacing: 8) {
                    localCountPill(label: "FASTS", value: "\(summary.totalFastCount)")
                    localCountPill(label: "WEIGHTS", value: "\(summary.weightCount)")
                    if summary.hasActiveFast {
                        localCountPill(label: "TIMER", value: "Active", highlight: true)
                    }
                }

                Text(healthKitManager.statusMessage)
                    .font(.caption)
                    .foregroundStyle(themeManager.secondaryTextColor)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()
                    .overlay(themeManager.borderColor)

                // Import Data from CSV (Fasty format)
                VStack(alignment: .leading, spacing: 10) {
                    Text("IMPORT DATA FROM CSV")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(themeManager.secondaryTextColor)

                    Button {
                        activeCSVImportKind = .fasts
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.and.arrow.down.fill")
                                .font(.body)
                                .foregroundStyle(themeManager.accentColor)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Import Fasts CSV (Fasty format)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Text("Imports start_date, end_date, goal_in_sec with deduplication")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .overlay(themeManager.borderColor)

                    Button {
                        activeCSVImportKind = .weights
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "scalemass.fill")
                                .font(.body)
                                .foregroundStyle(themeManager.accentColor)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Import Weights CSV (Fasty format)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Text("Imports weight_in_kg, date with timestamp deduplication")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if let feedback = inlineImportFeedback {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: feedback.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(feedback.isError ? Color.red : Color.green)
                                .font(.subheadline.weight(.bold))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(feedback.headline)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(feedback.isError ? Color.red : themeManager.primaryTextColor)
                                Text(feedback.detail)
                                    .font(.caption2)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer()
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill((feedback.isError ? Color.red : Color.green).opacity(0.12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder((feedback.isError ? Color.red : Color.green).opacity(0.35), lineWidth: 1)
                                )
                        )
                    }
                }

                Divider()
                    .overlay(themeManager.borderColor)

                Button {
                    timerManager.syncWidgetSharedState(reloadTimeline: true)
                    triggerToast("Synced active fast state to Home Screen Widget")
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                            .font(.body)
                            .foregroundStyle(themeManager.accentColor)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sync Home Screen Widget Now")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(themeManager.primaryTextColor)
                            Text("Pushes fast timer via Keychain & App Group container")
                                .font(.caption)
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider()
                    .overlay(themeManager.borderColor)

                Button {
                    guard summary.hasExportableData else {
                        triggerToast("No completed fasts or weights to export", isError: true)
                        return
                    }
                    if let url = CSVExporter.writeFastingCSVFile(
                        fastRecords: fastRecords,
                        weightRecords: weightRecords,
                        fileName: "FastDi_Full_Export.csv"
                    ) {
                        exportedCSVFile = ExportedCSVFile(url: url)
                    } else {
                        triggerToast("Failed to generate CSV export", isError: true)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.up.fill")
                            .font(.body)
                            .foregroundStyle(
                                summary.hasExportableData
                                    ? themeManager.accentColor
                                    : themeManager.secondaryTextColor.opacity(0.45)
                            )
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Export All Data (CSV)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(themeManager.primaryTextColor)
                            Text(summary.exportButtonSubtitle)
                                .font(.caption)
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider()
                    .overlay(themeManager.borderColor)

                Button(role: .destructive) {
                    showingResetConfirmation = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "trash.fill")
                            .font(.body)
                            .foregroundStyle(summary.hasAnyLocalData ? Color.red : themeManager.secondaryTextColor.opacity(0.45))
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Reset All Local Data")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(summary.hasAnyLocalData ? Color.red : themeManager.secondaryTextColor)
                            Text(summary.resetButtonSubtitle)
                                .font(.caption)
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }

                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!summary.hasAnyLocalData)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - Minimal Centered Version Footer (Matching Prayer & Qibla Settings Hub)

    private var aboutFooterSection: some View {
        VStack(spacing: 4) {
            Text("FastDi")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(themeManager.secondaryTextColor)

            Text("Version \(AppBuildInfo.version) (Build \(AppBuildInfo.buildNumber))")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(themeManager.secondaryTextColor.opacity(0.75))

            Text("Built \(AppBuildInfo.buildTimestamp)")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(themeManager.secondaryTextColor.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    // MARK: - Helpers

    private func localCountPill(label: String, value: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(themeManager.secondaryTextColor)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(highlight ? themeManager.accentColor : themeManager.primaryTextColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(themeManager.secondarySurfaceColor)
        )
    }

    private func sectionHeader(title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(themeManager.accentColor)
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(themeManager.secondaryTextColor)
        }
        .padding(.horizontal, 4)
    }

    private func toastBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toastIsError ? Color.red : themeManager.accentColor)
            Text(message)
                .font(.caption.weight(.bold))
                .foregroundStyle(themeManager.primaryTextColor)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(themeManager.secondarySurfaceColor)
                .overlay(
                    Capsule()
                        .strokeBorder(
                            (toastIsError ? Color.red : themeManager.accentColor).opacity(0.45),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        )
    }

    private func triggerToast(_ text: String, isError: Bool = false) {
        UINotificationFeedbackGenerator().notificationOccurred(isError ? .error : .success)
        withAnimation(.spring(duration: 0.3)) {
            toastIsError = isError
            toastMessage = text
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4.0))
            if toastMessage == text {
                withAnimation(.easeOut(duration: 0.25)) {
                    toastMessage = nil
                }
            }
        }
    }

    private func handleInMemoryCSVImport(
        kind: CSVImportKind,
        result: Result<(fileName: String, data: Data), Error>
    ) {
        switch result {
        case .failure(let error):
            let errMsg = error.localizedDescription
            inlineImportFeedback = InlineImportFeedback(
                isError: true,
                headline: "CSV Import Failed",
                detail: errMsg
            )
            triggerToast("Import error: \(errMsg)", isError: true)
            presentDelayedAlert(title: "CSV Import Failed", message: errMsg)

        case .success(let payload):
            do {
                let summary: CSVImportSummary
                switch kind {
                case .fasts:
                    summary = try CSVImporter.importFasts(from: payload.data, context: modelContext)
                    timerManager.refreshLastCompletedFast(from: modelContext)
                case .weights:
                    summary = try CSVImporter.importWeights(from: payload.data, context: modelContext)
                }

                inlineImportFeedback = InlineImportFeedback(
                    isError: false,
                    headline: "\(summary.headline) (\(payload.fileName))",
                    detail: summary.detailedMessage
                )
                iCloudBackupManager.scheduleAutoBackup(
                    context: modelContext,
                    timerManager: timerManager,
                    themeManager: themeManager
                )
                triggerToast(summary.headline, isError: false)
                presentDelayedAlert(
                    title: kind == .fasts ? "Fasts Import Complete" : "Weights Import Complete",
                    message: "File: \(payload.fileName)\n\(summary.detailedMessage)"
                )
            } catch {
                let errMsg = error.localizedDescription
                inlineImportFeedback = InlineImportFeedback(
                    isError: true,
                    headline: "Import Failed (\(payload.fileName))",
                    detail: errMsg
                )
                triggerToast("Import error: \(errMsg)", isError: true)
                presentDelayedAlert(title: "CSV Import Error", message: "File: \(payload.fileName)\n\(errMsg)")
            }
        }
    }

    private func presentDelayedAlert(title: String, message: String) {
        Task { @MainActor in
            // Wait briefly for UIDocumentPickerViewController sheet dismissal to complete
            // so UIKit never drops the UIAlertController presentation.
            try? await Task.sleep(for: .milliseconds(350))
            importAlertTitle = title
            importAlertMessage = message
            showingImportAlert = true
        }
    }

    private func resetAllLocalSwiftData() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        try? modelContext.delete(model: FastRecord.self)
        try? modelContext.delete(model: WeightRecord.self)
        try? modelContext.save()
        timerManager.clearAllPersistedTimerState()
        triggerToast("All local records erased")
    }
}

#if DEBUG
#Preview("SettingsView") {
    SettingsView()
        .environment(TimerManager())
        .environment(ThemeManager())
        .environment(HealthKitManager())
        .environment(ICloudBackupManager())
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
