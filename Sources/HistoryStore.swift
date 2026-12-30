import Foundation

/// The histories of both halves, by report ID, kept between launches.
final class HistoryStore {
    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BatteryBro")
    private let file = HistoryStore.folder.appendingPathComponent("history.json")
    private(set) var histories: [String: History] = [:]
    private var lastSave = Date.distantPast

    init() {
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            histories = try JSONDecoder().decode([String: History].self, from: data)
        } catch {
            // Keep the unreadable file rather than overwriting months of data.
            NSLog("BatteryBro: unreadable history: \(error)")
            let backup = HistoryStore.folder.appendingPathComponent("history-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: backup)
        }
    }

    subscript(id: UInt8) -> History { histories[String(id)] ?? History() }

    func record(_ reading: Reading, for id: UInt8, at now: Date) {
        let isNew = histories[String(id), default: History()].record(reading, at: now)
        if isNew || now.timeIntervalSince(lastSave) > 1800 { save(at: now) }
    }

    func save(at now: Date = Date()) {
        lastSave = now
        do {
            try FileManager.default.createDirectory(at: HistoryStore.folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(histories).write(to: file, options: .atomic)
        } catch {
            NSLog("BatteryBro: could not save the history: \(error)")
        }
    }
}
