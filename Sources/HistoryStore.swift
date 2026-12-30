import Foundation

/// The histories of both halves, by report ID, kept between launches. The dongle numbers the
/// halves, so the IDs stay the same on another Mac.
final class HistoryStore {
    private let file: URL
    private(set) var histories: [String: History] = [:]
    private var lastSave = Date.distantPast

    static let defaultFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BatteryBro")

    init(folder: URL = HistoryStore.defaultFolder) {
        file = folder.appendingPathComponent("history.json")
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            histories = try JSONDecoder().decode([String: History].self, from: data)
        } catch {
            // Keep the unreadable file rather than overwriting months of data.
            NSLog("BatteryBro: unreadable history: \(error)")
            let backup = folder.appendingPathComponent("history-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: backup)
        }
    }

    subscript(id: UInt8) -> History { histories[String(id)] ?? History() }

    var isEmpty: Bool { histories.values.allSatisfy(\.samples.isEmpty) }

    func record(_ reading: Reading, for id: UInt8, at now: Date) {
        let isNew = histories[String(id), default: History()].record(reading, at: now)
        if isNew || now.timeIntervalSince(lastSave) > 1800 { save(at: now) }
    }

    func save(at now: Date = Date()) {
        lastSave = now
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(histories).write(to: file, options: .atomic)
        } catch {
            NSLog("BatteryBro: could not save the history: \(error)")
        }
    }

    // MARK: Moving to another Mac

    struct ImportError: LocalizedError {
        var errorDescription: String? { "This is not a BatteryBro statistics file." }
    }

    func export(to url: URL) throws {
        try JSONEncoder().encode(histories).write(to: url, options: .atomic)
    }

    /// Reads an exported file without changing anything yet.
    static func read(_ url: URL) throws -> [String: History] {
        let data = try Data(contentsOf: url)
        let ids = Set(Dongle.halfReportIDs.map { String($0) })
        guard let histories = try? JSONDecoder().decode([String: History].self, from: data),
              !histories.isEmpty, ids.isSuperset(of: histories.keys), histories.values.allSatisfy(\.isValid)
        else { throw ImportError() }
        return histories
    }

    /// Replaces everything, with nothing by default.
    func replace(with new: [String: History] = [:]) {
        histories = new
        save()
    }
}
