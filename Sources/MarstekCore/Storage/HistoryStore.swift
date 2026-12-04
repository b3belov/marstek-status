import Foundation

public actor HistoryStore {
    public static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "MarstekStatus/history", directoryHint: .isDirectory)
    }

    public nonisolated let baseDirectory: URL

    public init(baseDirectory: URL = HistoryStore.defaultDirectory) {
        self.baseDirectory = baseDirectory
    }

    public nonisolated static func dayKey(for date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public func append(_ sample: TelemetrySample) throws {
        try Task.checkCancellation()
        let url = fileURL(for: Self.dayKey(for: sample.timestamp))
        let manager = FileManager.default
        try manager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        var line = try JSONEncoder().encode(sample)
        line.append(0x0A)
        if !manager.fileExists(atPath: url.path) {
            try line.write(to: url, options: .atomic)
            return
        }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let length = try handle.seekToEnd()
        if length > 0 {
            try handle.seek(toOffset: length - 1)
            if try handle.read(upToCount: 1)?.first != 0x0A { line.insert(0x0A, at: 0) }
        }
        try handle.write(contentsOf: line)
    }

    public func loadSamples(for dayKey: String) throws -> [TelemetrySample] {
        guard Self.isDayKey(dayKey) else { return [] }
        let url = fileURL(for: dayKey)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let decoder = JSONDecoder()
        return try Data(contentsOf: url).split(separator: 0x0A).compactMap {
            try? decoder.decode(TelemetrySample.self, from: Data($0))
        }.sorted { $0.timestamp < $1.timestamp }
    }

    public func availableDayKeys() throws -> [String] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: baseDirectory.path) else { return [] }
        return try manager.contentsOfDirectory(at: baseDirectory, includingPropertiesForKeys: [.isRegularFileKey],
                                               options: .skipsHiddenFiles)
            .filter { $0.pathExtension == "jsonl" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter(Self.isDayKey)
            .sorted()
    }

    public func pruneOlderThan(days: Int = 90, referenceDate: Date = Date()) throws {
        let calendar = Calendar.autoupdatingCurrent
        guard days >= 0, let cutoff = calendar.date(byAdding: .day, value: -days, to: referenceDate) else { return }
        let cutoffKey = Self.dayKey(for: cutoff)
        for day in try availableDayKeys() where day < cutoffKey {
            try FileManager.default.removeItem(at: fileURL(for: day))
        }
    }

    private func fileURL(for dayKey: String) -> URL {
        baseDirectory.appending(path: "\(dayKey).jsonl", directoryHint: .notDirectory)
    }

    private static func isDayKey(_ value: String) -> Bool {
        value.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil
    }
}
