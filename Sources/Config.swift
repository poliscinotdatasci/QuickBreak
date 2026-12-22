import Foundation

// MARK: - Paths

let home = FileManager.default.homeDirectoryForCurrentUser

/// Everything the app stores. QUICKBREAK_HOME points it elsewhere, for testing.
let baseDir: URL = {
    if let p = ProcessInfo.processInfo.environment["QUICKBREAK_HOME"] { return URL(fileURLWithPath: p) }
    return home.appendingPathComponent("Library/Application Support/QuickBreak")
}()
let configURL = baseDir.appendingPathComponent("config.json")
let rulesURL = baseDir.appendingPathComponent("rules.json")
let dataDir = baseDir.appendingPathComponent("data")
let logURL = dataDir.appendingPathComponent("events.jsonl")
let focusURL = home.appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")

/// Creates the data folder and puts the default classification rules in it.
func prepareFiles() {
    let fm = FileManager.default
    try? fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
    if !fm.fileExists(atPath: rulesURL.path), let src = Bundle.main.url(forResource: "rules", withExtension: "json") {
        try? fm.copyItem(at: src, to: rulesURL)
    }
}

// MARK: - Language

/// The interface language: English, else Chinese.
var english = false

func L(_ zh: String, _ en: String) -> String { return english ? en : zh }

// MARK: - Config

struct Config {
    /// "zh" or "en". Before the first save, follows the Mac's own language.
    static var firstLanguage = (Locale.preferredLanguages.first ?? "").hasPrefix("zh") ? "zh" : "en"
    var language = Config.firstLanguage
    var stretchIntervalMin = 50.0   // minutes of active work before a break
    var naturalBreakMin = 5.0       // away this long counts as a break and resets the timer
    var breakLockMin = 5.0          // break screen unlocks by itself after this
    var squatsRequired = 5
    var armsUpHoldSec = 5.0         // hold time for shoulder and waist stretches
    var neckHoldSec = 3.0
    var postponeMin = 5.0           // retry delay when the camera (or mic) is busy
    var postponeWhenMicInUse = true
    var maxMicPostpones = 3
    var waterIntervalMin = 60.0
    var weightKg = 65.0
    var cupML = 250
    var dailyWaterTargetML = Config.waterTarget(weightKg: 65)
    var waterSnoozeMin = 15.0
    var waterShowSec = 60.0         // the water reminder goes away by itself after this
    var dailyTargetHours = 5.0      // effective hours for a full workload score
    var trackActivity = true        // sample the front app for the work report
    var trackSites = true           // also sample the browser tab's host name

    /// 33 ml per kg a day, 70% of it at the desk, in steps of 50 ml.
    static func waterTarget(weightKg: Double) -> Int {
        return Int((weightKg * 33 * 0.7 / 50).rounded()) * 50
    }

    private static func readObject() -> [String: Any] {
        guard let data = try? Data(contentsOf: configURL) else { return [:] }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    static func load() -> Config {
        var c = Config()
        let obj = readObject()
        // Settings saved before version 0.2 have no language; those versions were Chinese only.
        if !obj.isEmpty { c.language = obj["language"] as? String == "en" ? "en" : "zh" }
        // Positive numbers only: a zero interval would fire reminders nonstop.
        func num(_ k: String, _ set: (Double) -> Void) {
            if let v = (obj[k] as? NSNumber)?.doubleValue, v > 0, v < 100_000 { set(v) }
        }
        num("stretchIntervalMin") { c.stretchIntervalMin = $0 }
        num("naturalBreakMin") { c.naturalBreakMin = $0 }
        num("breakLockMin") { c.breakLockMin = $0 }
        num("squatsRequired") { c.squatsRequired = max(1, Int($0)) }
        num("armsUpHoldSec") { c.armsUpHoldSec = $0 }
        num("neckHoldSec") { c.neckHoldSec = $0 }
        num("postponeMin") { c.postponeMin = $0 }
        num("maxMicPostpones") { c.maxMicPostpones = Int($0) }
        num("waterIntervalMin") { c.waterIntervalMin = $0 }
        num("weightKg") { c.weightKg = $0; c.dailyWaterTargetML = waterTarget(weightKg: $0) }
        num("cupML") { c.cupML = max(1, Int($0)) }
        num("dailyWaterTargetML") { c.dailyWaterTargetML = Int($0) }
        num("waterSnoozeMin") { c.waterSnoozeMin = $0 }
        num("waterShowSec") { c.waterShowSec = max(5, $0) }
        num("dailyTargetHours") { c.dailyTargetHours = $0 }
        if let v = obj["postponeWhenMicInUse"] as? Bool { c.postponeWhenMicInUse = v }
        if let v = obj["trackActivity"] as? Bool { c.trackActivity = v }
        if let v = obj["trackSites"] as? Bool { c.trackSites = v }
        return c
    }

    /// Writes every setting, keeping keys this version does not know.
    func save() throws {
        var obj = Config.readObject()
        let mine: [String: Any] = [
            "stretchIntervalMin": stretchIntervalMin, "naturalBreakMin": naturalBreakMin,
            "breakLockMin": breakLockMin, "squatsRequired": squatsRequired, "armsUpHoldSec": armsUpHoldSec,
            "neckHoldSec": neckHoldSec, "postponeMin": postponeMin, "postponeWhenMicInUse": postponeWhenMicInUse,
            "maxMicPostpones": maxMicPostpones, "waterIntervalMin": waterIntervalMin, "weightKg": weightKg,
            "cupML": cupML, "dailyWaterTargetML": dailyWaterTargetML, "waterSnoozeMin": waterSnoozeMin, "waterShowSec": waterShowSec,
            "dailyTargetHours": dailyTargetHours, "trackActivity": trackActivity, "trackSites": trackSites,
            "language": language,
        ]
        obj.merge(mine) { $1 }
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: configURL, options: .atomic)
    }

    var cupsTarget: Int { return max(1, Int((Double(dailyWaterTargetML) / Double(cupML)).rounded())) }
}

// MARK: - Event log (one JSON object per line)

func dayString(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

func logEvent(_ type: String, _ extra: [String: Any] = [:]) {
    var rec = extra
    rec["type"] = type
    let f = ISO8601DateFormatter()
    f.timeZone = TimeZone.current
    rec["ts"] = f.string(from: Date())
    guard var data = try? JSONSerialization.data(withJSONObject: rec, options: [.sortedKeys]) else { return }
    data.append(10)
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile()
        h.write(data)
        h.closeFile()
    } else {
        try? data.write(to: logURL)
    }
}

func readJSONLines(_ url: URL) -> [[String: Any]] {
    guard let data = try? Data(contentsOf: url) else { return [] }
    return data.split(separator: 10).compactMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
}

/// Cups of water and breaks on each day.
func countEvents() -> [String: (cups: Int, breaks: Int)] {
    var out: [String: (cups: Int, breaks: Int)] = [:]
    for e in readJSONLines(logURL) {
        guard let ts = e["ts"] as? String, let type = e["type"] as? String else { continue }
        let day = String(ts.prefix(10))
        if type == "water_drunk" { out[day, default: (0, 0)].cups += 1 }
        if type == "break_active" || type == "break_timeout" { out[day, default: (0, 0)].breaks += 1 }
    }
    return out
}

func countToday() -> (cups: Int, breaks: Int) { return countEvents()[dayString(Date())] ?? (0, 0) }
