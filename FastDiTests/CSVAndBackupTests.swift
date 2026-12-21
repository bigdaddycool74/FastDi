import Foundation
import SwiftData
import XCTest
@testable import FastDi

final class CSVAndBackupTests: XCTestCase {
    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([FastRecord.self, WeightRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - Fasty CSV Import & Deduplication

    @MainActor
    func testFastyCSVFastImportAndDeduplication() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)

        let csv = """
        start_date,end_date,goal_in_sec
        2026-12-01T20:00:00Z,2026-12-02T12:00:00Z,57600
        2026-12-03T20:00:00Z,2026-12-04T10:00:00Z,57600
        2026-12-05T20:00:00Z,,57600
        2026-12-06T20:00:00Z,2026-12-06T18:00:00Z,57600
        2026-12-07T20:00:00Z,2026-12-08T10:00:00Z,
        """
        let data = try XCTUnwrap(csv.data(using: .utf8))

        let firstSummary = try CSVImporter.importFasts(from: data, context: context)
        XCTAssertEqual(firstSummary.importedCount, 3)
        XCTAssertEqual(firstSummary.duplicateCount, 0)
        XCTAssertEqual(firstSummary.skippedInvalidCount, 2) // unfinished row + end<=start row
        XCTAssertEqual(firstSummary.totalRowsRead, 5)

        let fetched = try context.fetch(FetchDescriptor<FastRecord>(sortBy: [SortDescriptor(\.startDate)]))
        XCTAssertEqual(fetched.count, 3)
        XCTAssertTrue(fetched[0].isCompleted) // 16h >= 16h goal
        XCTAssertFalse(fetched[1].isCompleted) // 14h < 16h goal
        XCTAssertTrue(fetched[2].isCompleted) // no goal -> 14h >= 12h Flexi completion

        // Re-importing the same CSV skips all 3 valid rows as duplicates
        let secondSummary = try CSVImporter.importFasts(from: data, context: context)
        XCTAssertEqual(secondSummary.importedCount, 0)
        XCTAssertEqual(secondSummary.duplicateCount, 3)
        XCTAssertEqual(secondSummary.skippedInvalidCount, 2)
    }

    @MainActor
    func testFastyCSVWeightImportAndDeduplication() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)

        let csv = """
        weight_in_kg,date,apple_health_id
        75.2,2026-12-01T08:00:00Z,abc-1
        "74,8",2026-12-02T08:00:00Z,abc-2
        0,2026-12-03T08:00:00Z,abc-3
        -5.0,2026-12-04T08:00:00Z,abc-4
        """
        let data = try XCTUnwrap(csv.data(using: .utf8))

        let first = try CSVImporter.importWeights(from: data, context: context)
        XCTAssertEqual(first.importedCount, 2)
        XCTAssertEqual(first.duplicateCount, 0)
        XCTAssertEqual(first.skippedInvalidCount, 2)

        let records = try context.fetch(FetchDescriptor<WeightRecord>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0].weightKg, 75.2, accuracy: 0.001)
        XCTAssertEqual(records[1].weightKg, 74.8, accuracy: 0.001)

        let second = try CSVImporter.importWeights(from: data, context: context)
        XCTAssertEqual(second.importedCount, 0)
        XCTAssertEqual(second.duplicateCount, 2)
    }

    @MainActor
    func testCSVImporterErrorsForEmptyAndMissingColumns() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)

        XCTAssertThrowsError(try CSVImporter.importFasts(from: Data(), context: context))
        let badHeaderData = try XCTUnwrap("foo,bar\n1,2".data(using: .utf8))
        XCTAssertThrowsError(try CSVImporter.importFasts(from: badHeaderData, context: context))
        XCTAssertThrowsError(try CSVImporter.importWeights(from: badHeaderData, context: context))
    }

    func testCSVExporterSkipsActiveFast() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let completed = FastRecord(startDate: start, endDate: start.addingTimeInterval(18 * 3600), isCompleted: true)
        let active = FastRecord(startDate: start.addingTimeInterval(24 * 3600), endDate: nil, isCompleted: false)
        let weight = WeightRecord(date: start.addingTimeInterval(18 * 3600), weightKg: 72.4)

        let csv = CSVExporter.generateFastingCSV(fastRecords: [completed, active], weightRecords: [weight])
        let lines = csv.split(separator: "\n")
        XCTAssertEqual(lines.count, 2) // Header + 1 completed fast
        XCTAssertTrue(lines[0].contains("Duration_Hours"))
        XCTAssertTrue(lines[1].contains("18.00"))
        XCTAssertTrue(lines[1].contains("72.4"))
    }

    // MARK: - ICloudBackupManager Note (`n`) Round-Trips

    func testCompactFastBackupItemNoteRoundTripAndLegacyDecode() throws {
        let withNote = CompactFastBackupItem(
            s: 1_800_000_000,
            e: 1_800_057_600,
            c: 1,
            z: "16:8",
            n: "Strong energy at 16h"
        )
        let encoded = try JSONEncoder().encode(withNote)
        let decoded = try JSONDecoder().decode(CompactFastBackupItem.self, from: encoded)
        XCTAssertEqual(decoded, withNote)
        XCTAssertEqual(decoded.n, "Strong energy at 16h")

        // Legacy payload created before `n` existed must decode with n == nil
        let legacyJSON = #"{"s":1800000000,"e":1800057600,"c":1,"z":"16:8"}"#
        let legacyData = try XCTUnwrap(legacyJSON.data(using: .utf8))
        let decodedLegacy = try JSONDecoder().decode(CompactFastBackupItem.self, from: legacyData)
        XCTAssertNil(decodedLegacy.n)
        XCTAssertEqual(decodedLegacy.z, "16:8")
    }

    func testSnapshotLZFSERoundTripPreservesFastRecordNotes() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let original = FastRecord(
            startDate: start,
            endDate: start.addingTimeInterval(20 * 3600),
            isCompleted: true,
            targetZone: FastingZone.fatBurning.rawValue,
            note: "  Electrolytes helped a lot  "
        )
        XCTAssertEqual(original.note, "Electrolytes helped a lot") // Trimmed in init
        context.insert(original)
        try context.save()

        let snapshot = FastDiICloudBackupSnapshot(
            v: FastDiICloudBackupSnapshot.currentSchemaVersion,
            ts: Date.now.timeIntervalSince1970,
            appVersion: AppBuildInfo.version,
            fasts: [
                CompactFastBackupItem(
                    s: original.startDate.timeIntervalSince1970.rounded(),
                    e: original.endDate?.timeIntervalSince1970.rounded(),
                    c: original.isCompleted ? 1 : 0,
                    z: original.targetZone,
                    n: original.note
                )
            ],
            weights: [],
            settings: CompactSettingsBackupPayload(
                selectedPaletteRaw: AppThemePalette.vividCoral.rawValue,
                weightUnitRaw: WeightUnit.kg.rawValue,
                goalWeightKg: 70.0,
                syncHealthKitAutomatically: true,
                zoneMilestoneAlertsEnabled: true,
                fatBurningAlert12hEnabled: true,
                ketosisAlert18hEnabled: true,
                activeFastStartEpoch: nil,
                targetFastHours: 16.0,
                targetFastZone: FastingZone.fatBurning.rawValue,
                selectedPresetId: "16:8"
            )
        )

        let rawJSON = try JSONEncoder().encode(snapshot)
        let compressed = try (rawJSON as NSData).compressed(using: .lzfse) as Data
        let decompressed = try (compressed as NSData).decompressed(using: .lzfse) as Data
        let restored = try JSONDecoder().decode(FastDiICloudBackupSnapshot.self, from: decompressed)

        XCTAssertEqual(restored.fasts.count, 1)
        XCTAssertEqual(restored.fasts[0].n, "Electrolytes helped a lot")
        XCTAssertEqual(restored.fasts[0].c, 1)
    }

    func testLocalDataSummaryPluralizationAndFlags() {
        let empty = LocalDataSummary(fastRecords: [], weightRecords: [], hasActiveFast: false)
        XCTAssertFalse(empty.hasExportableData)
        XCTAssertFalse(empty.hasAnyLocalData)
        XCTAssertEqual(empty.exportButtonSubtitle, "No completed fasts or weight entries to export")

        let fast = FastRecord(startDate: .now.addingTimeInterval(-3600), endDate: .now, isCompleted: false)
        let weight = WeightRecord(date: .now, weightKg: 70.0)
        let single = LocalDataSummary(fastRecords: [fast], weightRecords: [weight], hasActiveFast: true)
        XCTAssertTrue(single.hasExportableData)
        XCTAssertTrue(single.hasAnyLocalData)
        XCTAssertEqual(single.fastsLabel, "1 fast")
        XCTAssertEqual(single.weightsLabel, "1 weight")
        XCTAssertTrue(single.resetConfirmationMessage.contains("currently running fast"))
    }
}
