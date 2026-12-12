import Foundation
import SwiftData

/// Detailed summary of a completed CSV/JSON import operation.
struct CSVImportSummary {
    let importedCount: Int
    let duplicateCount: Int
    let skippedInvalidCount: Int
    let totalRowsRead: Int
    let recordTypeLabel: String

    var headline: String {
        if importedCount > 0 && duplicateCount > 0 {
            let dupLabel = duplicateCount == 1 ? "duplicate" : "duplicates"
            return "Imported \(importedCount) \(recordTypeLabel) (\(duplicateCount) \(dupLabel) skipped)"
        } else if importedCount > 0 {
            return "Imported \(importedCount) new \(recordTypeLabel)"
        } else if duplicateCount > 0 {
            let dupLabel = duplicateCount == 1 ? "duplicate" : "duplicates"
            return "0 new \(recordTypeLabel) imported (\(duplicateCount) \(dupLabel) skipped)"
        } else {
            return "No valid \(recordTypeLabel) found to import"
        }
    }

    var detailedMessage: String {
        var parts: [String] = [
            "Imported: \(importedCount) new \(recordTypeLabel)"
        ]
        if duplicateCount > 0 {
            parts.append("Duplicates skipped: \(duplicateCount)")
        }
        if skippedInvalidCount > 0 {
            parts.append("Skipped/incomplete rows: \(skippedInvalidCount)")
        }
        parts.append("Total rows scanned: \(totalRowsRead)")
        return parts.joined(separator: "\n")
    }
}

/// Errors that can occur when importing historical Fasty CSV/JSON files.
enum CSVImportError: LocalizedError {
    case unreadableFile(String)
    case emptyFile
    case invalidEncoding
    case missingRequiredColumns(expected: String, found: [String])

    var errorDescription: String? {
        switch self {
        case .unreadableFile(let reason):
            return "Could not read file bytes into memory: \(reason)"
        case .emptyFile:
            return "The selected file is empty (0 rows found)."
        case .invalidEncoding:
            return "Unable to decode the file as UTF-8, UTF-16, or ASCII text."
        case .missingRequiredColumns(let expected, let found):
            let foundList = found.isEmpty ? "none" : found.joined(separator: ", ")
            return "Missing required columns (\(expected)). Found headers: [\(foundList)]."
        }
    }
}

/// Imports historical fasting sessions and weight logs from Fasty CSV (or JSON) exports into SwiftData.
enum CSVImporter {
    // MARK: - In-Memory File Byte Reader

    /// Reads raw file bytes directly into memory (`Data`), handling both security-scoped URLs
    /// and coordinated File Provider URLs under third-party distribution certificates.
    static func readFileBytesInMemory(from url: URL) throws -> Data {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        // First attempt: direct in-memory read (works immediately for asCopy:true temporary URLs)
        if let directData = try? Data(contentsOf: url, options: [.mappedIfSafe]), !directData.isEmpty {
            return directData
        }

        // Second attempt: NSFileCoordinator in-memory read for external File Provider / iCloud URLs
        var coordinatedData: Data?
        var coordinationError: NSError?
        var readError: Error?

        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { coordinatedURL in
            do {
                coordinatedData = try Data(contentsOf: coordinatedURL)
            } catch {
                readError = error
            }
        }

        if let data = coordinatedData {
            return data
        }

        if let readError {
            throw CSVImportError.unreadableFile(readError.localizedDescription)
        }
        if let coordinationError {
            throw CSVImportError.unreadableFile(coordinationError.localizedDescription)
        }

        throw CSVImportError.unreadableFile("File data was empty or inaccessible at \(url.lastPathComponent).")
    }

    // MARK: - Public In-Memory Data Import APIs

    /// Imports fasting sessions directly from in-memory file bytes (`Data`).
    /// Supports Fasty CSV (`start_date,end_date,goal_in_sec`), FastDi CSV, and JSON arrays.
    @MainActor
    static func importFasts(from data: Data, context: ModelContext) throws -> CSVImportSummary {
        guard !data.isEmpty else {
            throw CSVImportError.emptyFile
        }

        // Check if the file is JSON
        let trimmedText = try decodeText(from: data).trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedText.hasPrefix("[") || trimmedText.hasPrefix("{") {
            return try importFastsFromJSON(data: data, context: context)
        }

        let rows = parseCSVRows(from: trimmedText)
        guard let headerRow = rows.first, !headerRow.isEmpty else {
            throw CSVImportError.emptyFile
        }

        let headers = headerRow.map { normalizeHeader($0) }
        guard let startIdx = headers.firstIndex(where: {
            $0 == "start_date" || $0 == "start_time" || $0 == "start" || $0 == "startdate" || $0 == "started_at"
        }),
        let endIdx = headers.firstIndex(where: {
            $0 == "end_date" || $0 == "end_time" || $0 == "end" || $0 == "enddate" || $0 == "ended_at"
        }) else {
            throw CSVImportError.missingRequiredColumns(
                expected: "start_date, end_date",
                found: headers
            )
        }

        let goalIdx = headers.firstIndex(where: {
            $0 == "goal_in_sec" || $0 == "goal_seconds" || $0 == "goal" || $0 == "goal_sec" || $0 == "duration_hours"
        })
        let goalIsHours = (goalIdx != nil && headers[goalIdx!] == "duration_hours")

        // Fetch existing FastRecord entries to deduplicate by start & end timestamps (rounded to nearest second)
        let existingFasts = (try? context.fetch(FetchDescriptor<FastRecord>())) ?? []
        var seenSignatures = Set<String>()
        for fast in existingFasts {
            let end = fast.endDate ?? fast.startDate
            seenSignatures.insert(fastSignature(start: fast.startDate, end: end))
        }

        var importedCount = 0
        var duplicateCount = 0
        var skippedInvalidCount = 0
        let dataRows = Array(rows.dropFirst())

        for row in dataRows {
            guard row.count > max(startIdx, endIdx) else {
                skippedInvalidCount += 1
                continue
            }
            let rawStart = row[startIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            let rawEnd = row[endIdx].trimmingCharacters(in: .whitespacesAndNewlines)

            guard !rawStart.isEmpty,
                  let startDate = parseDate(rawStart) else {
                skippedInvalidCount += 1
                continue
            }

            // If end_date is empty (e.g. an active/unfinished fast row in Fasts.csv), skip it gracefully
            guard !rawEnd.isEmpty,
                  let endDate = parseDate(rawEnd),
                  endDate > startDate else {
                skippedInvalidCount += 1
                continue
            }

            let signature = fastSignature(start: startDate, end: endDate)
            if seenSignatures.contains(signature) {
                duplicateCount += 1
                continue
            }
            seenSignatures.insert(signature)

            let durationSeconds = endDate.timeIntervalSince(startDate)
            let durationHours = durationSeconds / 3600.0

            var goalSeconds: Double?
            if let goalIdx, goalIdx < row.count {
                let rawGoal = row[goalIdx]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: ",", with: ".")
                if let parsedGoal = Double(rawGoal), parsedGoal > 0 {
                    goalSeconds = goalIsHours ? (parsedGoal * 3600.0) : parsedGoal
                }
            }

            let isCompleted: Bool
            let targetZoneLabel: String
            let achievedZone = FastingZone.zone(forElapsedHours: durationHours)

            if let goalSeconds {
                isCompleted = durationSeconds >= goalSeconds
                let goalHours = Int((goalSeconds / 3600.0).rounded())
                targetZoneLabel = goalHours > 0 ? "\(goalHours)h • \(achievedZone.shortName)" : achievedZone.rawValue
            } else {
                isCompleted = durationHours >= 12.0
                targetZoneLabel = achievedZone.rawValue
            }

            let record = FastRecord(
                startDate: startDate,
                endDate: endDate,
                isCompleted: isCompleted,
                targetZone: targetZoneLabel
            )
            context.insert(record)
            importedCount += 1
        }

        if importedCount > 0 {
            try context.save()
        }

        return CSVImportSummary(
            importedCount: importedCount,
            duplicateCount: duplicateCount,
            skippedInvalidCount: skippedInvalidCount,
            totalRowsRead: dataRows.count,
            recordTypeLabel: importedCount == 1 ? "fast" : "fasts"
        )
    }

    /// Imports weight measurements directly from in-memory file bytes (`Data`).
    /// Supports Fasty CSV (`weight_in_kg,date,apple_health_id`), generic weight CSVs, and JSON arrays.
    @MainActor
    static func importWeights(from data: Data, context: ModelContext) throws -> CSVImportSummary {
        guard !data.isEmpty else {
            throw CSVImportError.emptyFile
        }

        let trimmedText = try decodeText(from: data).trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedText.hasPrefix("[") || trimmedText.hasPrefix("{") {
            return try importWeightsFromJSON(data: data, context: context)
        }

        let rows = parseCSVRows(from: trimmedText)
        guard let headerRow = rows.first, !headerRow.isEmpty else {
            throw CSVImportError.emptyFile
        }

        let headers = headerRow.map { normalizeHeader($0) }
        guard let weightIdx = headers.firstIndex(where: {
            $0 == "weight_in_kg" || $0 == "weight_kg" || $0 == "weight" || $0 == "bodymass" || $0 == "body_mass" || $0 == "value"
        }),
        let dateIdx = headers.firstIndex(where: {
            $0 == "date" || $0 == "timestamp" || $0 == "start_date" || $0 == "created_at" || $0 == "logged_at"
        }) else {
            throw CSVImportError.missingRequiredColumns(
                expected: "weight_in_kg, date",
                found: headers
            )
        }

        // Fetch existing WeightRecord entries to deduplicate by timestamp (rounded to nearest second)
        let existingWeights = (try? context.fetch(FetchDescriptor<WeightRecord>())) ?? []
        var seenTimestamps = Set<Int>()
        for entry in existingWeights {
            seenTimestamps.insert(Int(entry.date.timeIntervalSince1970.rounded()))
        }

        var importedCount = 0
        var duplicateCount = 0
        var skippedInvalidCount = 0
        let dataRows = Array(rows.dropFirst())

        for row in dataRows {
            guard row.count > max(weightIdx, dateIdx) else {
                skippedInvalidCount += 1
                continue
            }
            let rawWeight = row[weightIdx]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
            let rawDate = row[dateIdx].trimmingCharacters(in: .whitespacesAndNewlines)

            guard let weightKg = Double(rawWeight),
                  weightKg > 0,
                  let entryDate = parseDate(rawDate) else {
                skippedInvalidCount += 1
                continue
            }

            let timestampKey = Int(entryDate.timeIntervalSince1970.rounded())
            if seenTimestamps.contains(timestampKey) {
                duplicateCount += 1
                continue
            }
            seenTimestamps.insert(timestampKey)

            let record = WeightRecord(
                date: entryDate,
                weightKg: weightKg
            )
            context.insert(record)
            importedCount += 1
        }

        if importedCount > 0 {
            try context.save()
        }

        return CSVImportSummary(
            importedCount: importedCount,
            duplicateCount: duplicateCount,
            skippedInvalidCount: skippedInvalidCount,
            totalRowsRead: dataRows.count,
            recordTypeLabel: importedCount == 1 ? "weight record" : "weight records"
        )
    }

    // MARK: - JSON Fallback Importers

    @MainActor
    private static func importFastsFromJSON(data: Data, context: ModelContext) throws -> CSVImportSummary {
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let dictionaries: [[String: Any]]
        if let array = jsonObject as? [[String: Any]] {
            dictionaries = array
        } else if let root = jsonObject as? [String: Any],
                  let nested = (root["fasts"] ?? root["data"] ?? root["records"]) as? [[String: Any]] {
            dictionaries = nested
        } else {
            throw CSVImportError.missingRequiredColumns(expected: "start_date, end_date", found: ["JSON"])
        }

        let existingFasts = (try? context.fetch(FetchDescriptor<FastRecord>())) ?? []
        var seenSignatures = Set<String>()
        for fast in existingFasts {
            let end = fast.endDate ?? fast.startDate
            seenSignatures.insert(fastSignature(start: fast.startDate, end: end))
        }

        var importedCount = 0
        var duplicateCount = 0
        var skippedInvalidCount = 0

        for item in dictionaries {
            let rawStart = (item["start_date"] ?? item["startDate"] ?? item["start"])
            let rawEnd = (item["end_date"] ?? item["endDate"] ?? item["end"])
            guard let startDate = parseAnyDate(rawStart),
                  let endDate = parseAnyDate(rawEnd),
                  endDate > startDate else {
                skippedInvalidCount += 1
                continue
            }

            let signature = fastSignature(start: startDate, end: endDate)
            if seenSignatures.contains(signature) {
                duplicateCount += 1
                continue
            }
            seenSignatures.insert(signature)

            let durationSeconds = endDate.timeIntervalSince(startDate)
            let durationHours = durationSeconds / 3600.0
            let goalSec = parseAnyDouble(item["goal_in_sec"] ?? item["goalSeconds"] ?? item["goal"])
            let achievedZone = FastingZone.zone(forElapsedHours: durationHours)
            let isCompleted = goalSec != nil ? (durationSeconds >= goalSec!) : (durationHours >= 12.0)

            let record = FastRecord(
                startDate: startDate,
                endDate: endDate,
                isCompleted: isCompleted,
                targetZone: achievedZone.rawValue
            )
            context.insert(record)
            importedCount += 1
        }

        if importedCount > 0 {
            try context.save()
        }

        return CSVImportSummary(
            importedCount: importedCount,
            duplicateCount: duplicateCount,
            skippedInvalidCount: skippedInvalidCount,
            totalRowsRead: dictionaries.count,
            recordTypeLabel: importedCount == 1 ? "fast" : "fasts"
        )
    }

    @MainActor
    private static func importWeightsFromJSON(data: Data, context: ModelContext) throws -> CSVImportSummary {
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let dictionaries: [[String: Any]]
        if let array = jsonObject as? [[String: Any]] {
            dictionaries = array
        } else if let root = jsonObject as? [String: Any],
                  let nested = (root["weights"] ?? root["data"] ?? root["records"]) as? [[String: Any]] {
            dictionaries = nested
        } else {
            throw CSVImportError.missingRequiredColumns(expected: "weight_in_kg, date", found: ["JSON"])
        }

        let existingWeights = (try? context.fetch(FetchDescriptor<WeightRecord>())) ?? []
        var seenTimestamps = Set<Int>()
        for entry in existingWeights {
            seenTimestamps.insert(Int(entry.date.timeIntervalSince1970.rounded()))
        }

        var importedCount = 0
        var duplicateCount = 0
        var skippedInvalidCount = 0

        for item in dictionaries {
            let rawWeight = item["weight_in_kg"] ?? item["weightKg"] ?? item["weight"] ?? item["value"]
            let rawDate = item["date"] ?? item["timestamp"] ?? item["created_at"]
            guard let weightKg = parseAnyDouble(rawWeight),
                  weightKg > 0,
                  let entryDate = parseAnyDate(rawDate) else {
                skippedInvalidCount += 1
                continue
            }

            let timestampKey = Int(entryDate.timeIntervalSince1970.rounded())
            if seenTimestamps.contains(timestampKey) {
                duplicateCount += 1
                continue
            }
            seenTimestamps.insert(timestampKey)

            let record = WeightRecord(date: entryDate, weightKg: weightKg)
            context.insert(record)
            importedCount += 1
        }

        if importedCount > 0 {
            try context.save()
        }

        return CSVImportSummary(
            importedCount: importedCount,
            duplicateCount: duplicateCount,
            skippedInvalidCount: skippedInvalidCount,
            totalRowsRead: dictionaries.count,
            recordTypeLabel: importedCount == 1 ? "weight record" : "weight records"
        )
    }

    // MARK: - Date & CSV Parsing Helpers

    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFormatterStandard: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let fallbackDateFormatters: [DateFormatter] = {
        let patterns = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss.SSS Z",
            "yyyy-MM-dd HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "MM/dd/yyyy HH:mm:ss",
            "MM/dd/yyyy HH:mm",
            "dd/MM/yyyy HH:mm:ss"
        ]
        return patterns.map { pattern in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = pattern
            return df
        }
    }()

    /// Parses ISO 8601 dates (including `"2024-08-26T00:30:00Z"` and fractional seconds)
    /// as well as common CSV and Unix epoch date representations.
    static func parseDate(_ raw: String) -> Date? {
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}\"' \t\r\n"))
        guard !cleaned.isEmpty else { return nil }

        if let date = isoFormatterWithFractional.date(from: cleaned) {
            return date
        }
        if let date = isoFormatterStandard.date(from: cleaned) {
            return date
        }
        for formatter in fallbackDateFormatters {
            if let date = formatter.date(from: cleaned) {
                return date
            }
        }
        if let numeric = Double(cleaned), numeric > 100_000_000 {
            // Support both Unix seconds and Unix milliseconds
            let seconds = numeric > 10_000_000_000 ? (numeric / 1000.0) : numeric
            return Date(timeIntervalSince1970: seconds)
        }
        return nil
    }

    private static func parseAnyDate(_ value: Any?) -> Date? {
        if let str = value as? String {
            return parseDate(str)
        }
        if let num = value as? Double {
            let seconds = num > 10_000_000_000 ? (num / 1000.0) : num
            return Date(timeIntervalSince1970: seconds)
        }
        if let num = value as? Int {
            let d = Double(num)
            let seconds = d > 10_000_000_000 ? (d / 1000.0) : d
            return Date(timeIntervalSince1970: seconds)
        }
        return nil
    }

    private static func parseAnyDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String {
            let normalized = s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
            return Double(normalized)
        }
        return nil
    }

    private static func fastSignature(start: Date, end: Date) -> String {
        let s = Int(start.timeIntervalSince1970.rounded())
        let e = Int(end.timeIntervalSince1970.rounded())
        return "\(s)_\(e)"
    }

    private static func normalizeHeader(_ raw: String) -> String {
        raw.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}\"' \t\r\n"))
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
    }

    private static func decodeText(from data: Data) throws -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return utf16
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        if let ascii = String(data: data, encoding: .ascii) {
            return ascii
        }
        throw CSVImportError.invalidEncoding
    }

    /// RFC 4180-compatible CSV tokenizer supporting quoted fields, auto-detected delimiters (`,`, `;`, `\t`),
    /// and both CRLF and LF line breaks.
    private static func parseCSVRows(from text: String) -> [[String]] {
        let normalizedText = text
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Auto-detect delimiter from the first header line (comma, semicolon, or tab)
        let firstLine = normalizedText.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        let delimiter: Character = {
            let commaCount = firstLine.filter { $0 == "," }.count
            let semiCount = firstLine.filter { $0 == ";" }.count
            let tabCount = firstLine.filter { $0 == "\t" }.count
            if semiCount > commaCount && semiCount >= tabCount { return ";" }
            if tabCount > commaCount && tabCount > semiCount { return "\t" }
            return ","
        }()

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var insideQuotes = false

        let chars = Array(normalizedText)
        var idx = 0
        while idx < chars.count {
            let char = chars[idx]
            if char == "\"" {
                if insideQuotes && idx + 1 < chars.count && chars[idx + 1] == "\"" {
                    // RFC 4180 escaped quote inside quoted field
                    currentField.append("\"")
                    idx += 2
                    continue
                }
                insideQuotes.toggle()
            } else if char == delimiter && !insideQuotes {
                currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
                currentField = ""
            } else if char == "\n" && !insideQuotes {
                currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
                if !currentRow.allSatisfy({ $0.isEmpty }) {
                    rows.append(currentRow)
                }
                currentRow = []
                currentField = ""
            } else {
                currentField.append(char)
            }
            idx += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
            if !currentRow.allSatisfy({ $0.isEmpty }) {
                rows.append(currentRow)
            }
        }

        return rows
    }
}

/// Lazily generates CSV exports on demand (never inside SwiftUI `body`) using O(F + W) day-indexed lookups
/// and cached `DateFormatter` instances.
enum CSVExporter {
    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()

    /// Builds CSV rows (`Date,Start_Time,End_Time,Duration_Hours,Max_Zone,Weight_Kg`) in O(F + W) time.
    static func generateFastingCSV(
        fastRecords: [FastRecord],
        weightRecords: [WeightRecord]
    ) -> String {
        let calendar = Calendar.current
        var weightsByDay: [Date: WeightRecord] = [:]
        weightsByDay.reserveCapacity(weightRecords.count)
        for weight in weightRecords {
            let day = calendar.startOfDay(for: weight.date)
            if weightsByDay[day] == nil {
                weightsByDay[day] = weight
            }
        }

        var lines: [String] = []
        lines.reserveCapacity(fastRecords.count + 1)
        lines.append("Date,Start_Time,End_Time,Duration_Hours,Max_Zone,Weight_Kg")

        for fast in fastRecords {
            guard let endDate = fast.endDate else { continue }
            let dateCol = dateFormatter.string(from: endDate)
            let startCol = timeFormatter.string(from: fast.startDate)
            let endCol = timeFormatter.string(from: endDate)
            let hoursCol = String(format: "%.2f", fast.durationHours)
            let zoneCol = PeakFastZone.from(hours: fast.durationHours).csvLabel
            let matchingWeight = weightsByDay[calendar.startOfDay(for: endDate)]
                ?? weightsByDay[calendar.startOfDay(for: fast.startDate)]
            let weightCol = matchingWeight.map { String(format: "%.1f", $0.weightKg) } ?? ""
            lines.append("\(dateCol),\(startCol),\(endCol),\(hoursCol),\(zoneCol),\(weightCol)")
        }

        return lines.joined(separator: "\n")
    }

    /// Writes the generated CSV to a temporary file suitable for `UIActivityViewController`.
    static func writeFastingCSVFile(
        fastRecords: [FastRecord],
        weightRecords: [WeightRecord],
        fileName: String
    ) -> URL? {
        let csv = generateFastingCSV(fastRecords: fastRecords, weightRecords: weightRecords)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
