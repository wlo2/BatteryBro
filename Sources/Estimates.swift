import Foundation

/// A reading that did not change from `start` to `end`, apart from small wobbles.
struct Sample: Codable, Equatable {
    var start: Date
    var end: Date
    var level: Int
    var charging: Bool
}

/// Everything one half has reported while it was on, oldest first.
struct History: Codable, Equatable {
    private(set) var samples: [Sample] = []

    /// A longer silence, such as a holiday, says nothing about normal use.
    static let maxGap: TimeInterval = 4 * 86400

    /// Returns true if this adds a sample. A cell in use only loses charge, so a slightly higher
    /// level is a wobble and just extends the last sample.
    @discardableResult
    mutating func record(_ reading: Reading, at now: Date) -> Bool {
        // 0% is either a half that is off or an empty one on a charger, whose real level is unknown.
        guard reading.level > 0 else { return false }
        if let last = samples.last, last.charging == reading.charging,
           last.level == reading.level || !last.charging && (1...2).contains(reading.level - last.level),
           now.timeIntervalSince(last.end) <= History.maxGap {
            samples[samples.count - 1].end = max(last.end, now)
            return false
        }
        samples.append(Sample(start: now, end: now, level: reading.level, charging: reading.charging))
        return true
    }

    /// Whether the samples could have been recorded, for files from elsewhere.
    var isValid: Bool {
        samples.allSatisfy { (1...100).contains($0.level) && $0.start <= $0.end }
            && zip(samples, samples.dropFirst()).allSatisfy { $0.end <= $1.start }
    }
}

/// The charge in a typical LiPo cell at a level reported by ZMK, both from 0 to 1.
/// It stands in for whatever has not been observed on the real cell yet.
func typicalCharge(atLevel level: Double) -> Double {
    // Percent of charge at 3.45, 3.50 ... 4.20 V with no load, from
    // https://applied-ee.github.io/embedded/docs/power-battery/li-ion-integration/fuel-gauging-and-soc/
    let table = [8, 12, 16, 22, 30, 38, 45, 52, 58, 65, 72, 78, 84, 90, 95, 100].map(Double.init)
    let position = min(max(level, 0), 100) * 0.15
    let index = min(Int(position), table.count - 2)
    let percent = table[index] + (table[index + 1] - table[index]) * (position - Double(index))
    return (percent - table[0]) / (100 - table[0])
}

/// How long a half lasts, in calendar time and so including nights and weekends.
/// Learned from how long it took to fall through each 5% band.
struct UsageModel {
    static let bandCount = 20
    static let bandWidth = 5.0

    /// The part of a full charge whose bands were all observed, from 0 to 1.
    private(set) var observed = 0.0
    private var hours = [Double](repeating: 0, count: bandCount)

    init(_ history: History) {
        var seen = [[Double]](repeating: [], count: UsageModel.bandCount)
        for discharge in UsageModel.discharges(in: history.samples) {
            for (band, hours) in UsageModel.bandHours(of: discharge) { seen[band].append(hours) }
        }
        let shares = (0..<UsageModel.bandCount).map {
            typicalCharge(atLevel: Double($0 + 1) * UsageModel.bandWidth) - typicalCharge(atLevel: Double($0) * UsageModel.bandWidth)
        }
        // Only the last cycles, since use changes and cells age.
        let learned = seen.map { $0.isEmpty ? nil : $0.suffix(5).reduce(0, +) / Double($0.suffix(5).count) }
        observed = zip(learned, shares).reduce(0) { $0 + ($1.0 == nil ? 0 : $1.1) }
        guard observed > 0 else { return }
        let hoursPerCharge = learned.compactMap { $0 }.reduce(0, +) / observed
        hours = zip(learned, shares).map { $0 ?? $1 * hoursPerCharge }
    }

    /// Hours from full to empty, once enough of a charge has been observed. This is rough until
    /// the model is calibrated, because it assumes a typical cell for the rest.
    var fullHours: Double? { observed >= UsageModel.enough ? hours.reduce(0, +) : nil }
    static let enough = 0.25

    func hoursLeft(atLevel level: Double) -> Double? {
        guard fullHours != nil else { return nil }
        let position = min(max(level, 0), 100) / UsageModel.bandWidth
        let whole = Int(position)
        let partial = whole < hours.count ? hours[whole] * (position - Double(whole)) : 0
        return hours[..<whole].reduce(0, +) + partial
    }

    /// True once about one full cycle has been observed, in one go or in parts.
    var isCalibrated: Bool { observed >= UsageModel.full }
    static let full = 0.8

    /// The charge left in percent: the share of its running time a half still has,
    /// or ZMK's own figure until there is enough data.
    func percent(atLevel level: Int) -> Double {
        guard isCalibrated, let full = fullHours, full > 0, let left = hoursLeft(atLevel: Double(level))
        else { return Double(level) }
        return left / full * 100
    }

    /// Splits the history into stretches of plain use.
    private static func discharges(in samples: [Sample]) -> [[Sample]] {
        var result: [[Sample]] = []
        var current: [Sample] = []
        var settled = Date.distantPast
        var lowest = Int.max
        func finish() {
            if current.count > 1 { result.append(current) }
            current = []
            lowest = .max
        }
        for (index, sample) in samples.enumerated() {
            if sample.charging { finish(); continue }
            if index > 0 {
                let previous = samples[index - 1]
                // The voltage drops quickly at first after charging.
                if previous.charging { settled = sample.start + 1800 }
                if sample.start.timeIntervalSince(previous.end) > History.maxGap { finish() }
            }
            // It was charged while the app was not watching.
            if lowest != .max, sample.level >= lowest + 5 { finish() }
            guard sample.end > settled else { continue }
            lowest = min(lowest, sample.level)
            var sample = sample
            sample.start = max(sample.start, settled)
            current.append(sample)
        }
        finish()
        return result
    }

    /// The hours spent in each band that a discharge crossed from top to bottom.
    private static func bandHours(of discharge: [Sample]) -> [(Int, Double)] {
        // The level wobbles with load and temperature, so only new lows count.
        var lows: [(level: Double, time: Date)] = []
        for sample in discharge where lows.isEmpty || Double(sample.level) < lows.last!.level {
            lows.append((Double(sample.level), sample.start))
        }
        func time(at level: Double) -> Date? {
            if lows[0].level == level { return lows[0].time }
            for (a, b) in zip(lows, lows.dropFirst()) where a.level > level && b.level <= level {
                return a.time + b.time.timeIntervalSince(a.time) * (a.level - level) / (a.level - b.level)
            }
            return nil
        }
        return (0..<bandCount).compactMap { band in
            guard let top = time(at: Double(band + 1) * bandWidth), let bottom = time(at: Double(band) * bandWidth)
            else { return nil }
            return (band, bottom.timeIntervalSince(top) / 3600)
        }
    }
}

/// How long charging takes, learned from charges watched from start to full.
struct ChargeModel {
    /// Hours from empty to full, scaled up from each charge that was watched, oldest first.
    private(set) var fullHours: [Double] = []
    /// The charge going on now: when it began and the level before it.
    private(set) var current: (began: Date, level: Int)?

    static let chargesForHealth = 6

    init(_ history: History) {
        let samples = history.samples
        var index = 0
        while index < samples.count {
            guard samples[index].charging else { index += 1; continue }
            let first = index
            while index < samples.count, samples[index].charging { index += 1 }
            let run = samples[first..<index]
            // Without a reading right before it, neither the start nor the level is known.
            guard first > 0, ChargeModel.isClose(samples[first - 1], run.first!) else { continue }
            let level = samples[first - 1].level
            guard index < samples.count else {
                current = (run.first!.start, level)
                break
            }
            let needed = 1 - typicalCharge(atLevel: Double(level))
            guard needed >= 0.3, ChargeModel.isClose(run.last!, samples[index]), ChargeModel.reachedFull(run) else { continue }
            fullHours.append(samples[index].start.timeIntervalSince(run.first!.start) / 3600 / needed)
        }
    }

    private static func isClose(_ a: Sample, _ b: Sample) -> Bool { b.start.timeIntervalSince(a.end) <= 660 }

    /// The charger only says that it stopped, not why. A full cell first spends a while at its
    /// highest voltage, unlike one that was unplugged early.
    private static func reachedFull(_ run: ArraySlice<Sample>) -> Bool {
        let top = run.last!.level
        guard top >= 95, let plateau = run.first(where: { $0.level >= top - 1 }) else { return false }
        return run.last!.end.timeIntervalSince(plateau.start) >= 900
    }

    /// Hours until full from this level, or for the rest of the current charge.
    func hoursToFull(fromLevel level: Int, at now: Date) -> Double? {
        guard !fullHours.isEmpty else { return nil }
        let full = ChargeModel.mean(fullHours.suffix(5))
        guard let current else { return full * (1 - typicalCharge(atLevel: Double(level))) }
        let total = full * (1 - typicalCharge(atLevel: Double(current.level)))
        return max(0, total - now.timeIntervalSince(current.began) / 3600)
    }

    /// The capacity compared with the first charges, from 0 to 1. The charger supplies a fixed
    /// current, so a worn cell that holds less is full sooner.
    var health: Double? {
        guard fullHours.count >= ChargeModel.chargesForHealth else { return nil }
        return min(1, ChargeModel.mean(fullHours.suffix(3)) / ChargeModel.mean(fullHours.prefix(3)))
    }

    private static func mean(_ values: ArraySlice<Double>) -> Double { values.reduce(0, +) / Double(values.count) }
}
