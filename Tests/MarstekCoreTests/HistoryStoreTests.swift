import Foundation
import MarstekCore
import Testing

private func reading(at date: Date) -> TelemetrySample {
    PowerMetricsNormalizer.normalize(es: ESStatusResult(batSoc: FlexibleDouble(76)), bat: nil, mode: nil,
                                     wifi: nil, settings: AppSettings(), timestamp: date)
}

@Test func historyOrdersSamplesAndSkipsMalformedLines() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = HistoryStore(baseDirectory: url)
    let day = Calendar.current.startOfDay(for: Date())
    let dayKey = HistoryStore.dayKey(for: day)
    let later = reading(at: day.addingTimeInterval(600))
    let earlier = reading(at: day.addingTimeInterval(300))
    try await store.append(later)
    let file = try FileHandle(forWritingTo: url.appending(path: "\(dayKey).jsonl"))
    try file.seekToEnd()
    try file.write(contentsOf: Data("interrupted write".utf8))
    try file.close()
    try await store.append(earlier)
    #expect(try await store.loadSamples(for: dayKey) == [earlier, later])
    #expect(try await store.loadSamples(for: "../elsewhere").isEmpty)
}

@Test func pruningUsesLocalDayKeysAndKeepsCutoffDay() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = HistoryStore(baseDirectory: url)
    let now = Calendar.current.startOfDay(for: Date.now).addingTimeInterval(3600)
    let cutoff = try #require(Calendar.current.date(byAdding: .day, value: -90, to: now))
    let old = try #require(Calendar.current.date(byAdding: .day, value: -91, to: now))
    for date in [now, old, cutoff] { try await store.append(reading(at: date)) }
    #expect(try await store.availableDayKeys() == [old, cutoff, now].map(HistoryStore.dayKey(for:)))
    try await store.pruneOlderThan(referenceDate: now)
    #expect(try await store.availableDayKeys() == [cutoff, now].map(HistoryStore.dayKey(for:)))
}
