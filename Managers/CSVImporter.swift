import Foundation
import SwiftData

/// Errors that can occur when importing historical Fasty CSV files.
enum CSVImportError: LocalizedError {
    case emptyFile
    case invalidEncoding
    case missingRequiredColumns(expected: String)

    var errorDescription: String? {
        switch self {
        case .emptyFile:
            return "The selected CSV file is empty."
        case .invalidEncoding:
            return "Unable to decode the CSV file as UTF-8 text."
        case .missingRequiredColumns(let expected):
            return "Missing required CSV columns (\(expected))."
        }
    }
}

/// Imports historical fasting sessions and weight logs from Fasty CSV exports into SwiftData.
enum CSVImporter {
    // MARK: - Public Import APIs

    /// Imports fasting sessions from a Fasty CSV file (`start_date`, `end_date`, `goal_in_sec`).
    /// Deduplicates against existing `FastRecord` entries by start/end timestamps.
    /// - Returns: The number of newly inserted `FastRecord` entries.
    @MainActor
    static func importFasts(from url: URL, context: ModelContext) throws -> Int {
        let csvText = try readSecurityScopedText(from: url)
        let rows = parseCSVRows(from: csvText)
        guard let headerRow = rows.first, !headerRow.isEmpty else {
            throw CSVImportError.emptyFile
        }

        let headers = headerRow.map { normalizeHeader($0) }
        guard let startIdx = headers.firstIndex(where: { $0 == "start_date" || $0 == "start_time" || $0 == "start" }),
              let endIdx = headers.firstIndex(where: { $0 == "end_date" || $0 == "end_time" || $0 == "end" }) else {
            throw CSVImportError.missingRequiredColumns(expected: "start_date, end_date")
        }
        let goalIdx = headers.firstIndex(where: { $0 == "goal_in_sec" || $0 == "goal_seconds" || $0 == "goal" })

        // Fetch existing FastRecord entries to deduplicate by start & end timestamps (rounded to nearest second)
        let existingFasts = (try? context.fetch(FetchDescriptor<FastRecord>())) ?? []
        var seenSignatures = Set<String>()
        for fast in existingFasts {
            let end = fast.endDate ?? fast.startDate
            seenSignatures.insert(fastSignature(start: fast.startDate, end: end))
        }

        var importedCount = 0

        for row in rows.dropFirst() {
            guard row.count > max(startIdx, endIdx) else { continue }
            let rawStart = row[startIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            let rawEnd = row[endIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawStart.isEmpty, !rawEnd.isEmpty,
                  let startDate = parseDate(rawStart),
                  let endDate = parseDate(rawEnd),
                  endDate > startDate else {
                continue
            }

            let signature = fastSignature(start: startDate, end: endDate)
            guard !seenSignatures.contains(signature) else {
                continue
            }
            seenSignatures.insert(signature)

            let durationSeconds = endDate.timeIntervalSince(startDate)
            let durationHours = durationSeconds / 3600.0

            var goalSeconds: Double?
            if let goalIdx, goalIdx < row.count {
                let rawGoal = row[goalIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                if let parsedGoal = Double(rawGoal), parsedGoal > 0 {
                    goalSeconds = parsedGoal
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

        return importedCount
    }

    /// Imports weight measurements from a Fasty CSV file (`weight_in_kg`, `date`, optional `apple_health_id`).
    /// Deduplicates against existing `WeightRecord` entries by timestamp.
    /// - Returns: The number of newly inserted `WeightRecord` entries.
    @MainActor
    static func importWeights(from url: URL, context: ModelContext) throws -> Int {
        let csvText = try readSecurityScopedText(from: url)
        let rows = parseCSVRows(from: csvText)
        guard let headerRow = rows.first, !headerRow.isEmpty else {
            throw CSVImportError.emptyFile
        }

        let headers = headerRow.map { normalizeHeader($0) }
        guard let weightIdx = headers.firstIndex(where: { $0 == "weight_in_kg" || $0 == "weight_kg" || $0 == "weight" }),
              let dateIdx = headers.firstIndex(where: { $0 == "date" || $0 == "timestamp" || $0 == "start_date" }) else {
            throw CSVImportError.missingRequiredColumns(expected: "weight_in_kg, date")
        }
        // Optional `apple_health_id` column is recognized if present
        _ = headers.firstIndex(where: { $0 == "apple_health_id" })

        // Fetch existing WeightRecord entries to deduplicate by timestamp (rounded to nearest second)
        let existingWeights = (try? context.fetch(FetchDescriptor<WeightRecord>())) ?? []
        var seenTimestamps = Set<Int>()
        for entry in existingWeights {
            seenTimestamps.insert(Int(entry.date.timeIntervalSince1970.rounded()))
        }

        var importedCount = 0

        for row in rows.dropFirst() {
            guard row.count > max(weightIdx, dateIdx) else { continue }
            let rawWeight = row[weightIdx]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
            let rawDate = row[dateIdx].trimmingCharacters(in: .whitespacesAndNewlines)

            guard let weightKg = Double(rawWeight),
                  weightKg > 0,
                  let entryDate = parseDate(rawDate) else {
                continue
            }

            let timestampKey = Int(entryDate.timeIntervalSince1970.rounded())
            guard !seenTimestamps.contains(timestampKey) else {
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

        return importedCount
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
            "yyyy-MM-dd HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd"
        ]
        return patterns.map { pattern in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = pattern
            return df
        }
    }()

    /// Parses ISO 8601 dates (including fractional seconds like `"2024-08-26T00:30:00Z"` or `"2024-08-26T00:30:00.123Z"`)
    /// as well as common CSV date representations.
    static func parseDate(_ raw: String) -> Date? {
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t\r\n"))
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
        if let unixSeconds = Double(cleaned), unixSeconds > 100_000_000 {
            return Date(timeIntervalSince1970: unixSeconds)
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
    }

    private static func readSecurityScopedText(from url: URL) throws -> String {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: url)
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return utf16
        }
        if let ascii = String(data: data, encoding: .ascii) {
            return ascii
        }
        throw CSVImportError.invalidEncoding
    }

    /// RFC 4180-compatible CSV tokenizer supporting quoted fields and both CRLF and LF line breaks.
    private static func parseCSVRows(from text: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var insideQuotes = false

        let normalizedText = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var iterator = normalizedText.makeIterator()
        while let char = iterator.next() {
            if char == "\"" {
                insideQuotes.toggle()
            } else if char == "," && !insideQuotes {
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
