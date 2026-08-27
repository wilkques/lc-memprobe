import Foundation

final class RunLog {

    static let shared = RunLog()

    private let url: URL
    private var handle: FileHandle?
    private let queue = DispatchQueue(label: "dev.cyril.memprobe.runlog")
    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    /// 這次啟動時、寫入任何新東西「之前」讀到的上一輪結果
    let previousRunSummary: String

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        url = docs.appendingPathComponent("memprobe-log.txt")

        // 先讀舊的、做判讀,再開檔案續寫
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        previousRunSummary = RunLog.summarize(old)

        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
    }

    var fileURL: URL { url }

    func append(_ line: String) {
        let stamped = "[\(RunLog.fmt.string(from: Date()))] \(line)\n"
        queue.sync {
            guard let d = stamped.data(using: .utf8) else { return }
            try? handle?.write(contentsOf: d)
            // fsync:被 jetsam SIGKILL 時 buffer 不會遺失,這行是整個方案的命脈
            try? handle?.synchronize()
        }
    }

    /// 同步寫一份高水位到 UserDefaults 當雙保險
    func recordHighWater(totalMB: Int, footprintMB: Int) {
        let d = UserDefaults.standard
        if totalMB > d.integer(forKey: "hw.totalMB") {
            d.set(totalMB, forKey: "hw.totalMB")
            d.set(footprintMB, forKey: "hw.footprintMB")
            d.set(Date().timeIntervalSince1970, forKey: "hw.at")
        }
    }

    var allTimeHighWater: (totalMB: Int, footprintMB: Int, at: Date)? {
        let d = UserDefaults.standard
        let t = d.integer(forKey: "hw.totalMB")
        guard t > 0 else { return nil }
        return (t, d.integer(forKey: "hw.footprintMB"),
                Date(timeIntervalSince1970: d.double(forKey: "hw.at")))
    }

    func readAll() -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }

    func clear() {
        queue.sync {
            try? handle?.truncate(atOffset: 0)
            try? handle?.synchronize()
        }
        let d = UserDefaults.standard
        d.removeObject(forKey: "hw.totalMB")
        d.removeObject(forKey: "hw.footprintMB")
        d.removeObject(forKey: "hw.at")
    }

    // MARK: - 上一輪判讀

    /// 規則:如果 log 的最後一行還停在 ALLOC / MEMWARN,代表上一輪是「配置到一半直接消失」
    /// (正常結束會留下 RUN STOP / RELEASE / MALLOC-NULL)。
    private static func summarize(_ text: String) -> String {
        let lines = text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        guard let last = lines.last else { return "(沒有先前紀錄)" }

        var maxTotal = 0
        var maxFootprint = 0
        for l in lines.reversed() {
            if l.contains("RUN START") { break }
            if let t = value(in: l, key: "total="), t > maxTotal { maxTotal = t }
            if let f = value(in: l, key: "footprint="), f > maxFootprint { maxFootprint = f }
        }

        if last.contains("ALLOC") || last.contains("MEMWARN") {
            return "⛔️ 上一輪在 累計 \(maxTotal) MB / footprint \(maxFootprint) MB 時「被系統終止」"
                 + "(log 沒有正常結束紀錄 → jetsam)"
        }
        if last.contains("MALLOC-NULL") {
            return "⚠️ 上一輪 malloc 回傳 NULL 於 \(maxTotal) MB(位址空間耗盡,非 jetsam)"
        }
        if last.contains("RUN STOP") || last.contains("RELEASE") {
            return "✅ 上一輪正常結束,最高到 \(maxTotal) MB / footprint \(maxFootprint) MB"
        }
        return "上一輪最後一行:\(last)"
    }

    private static func value(in line: String, key: String) -> Int? {
        guard let r = line.range(of: key) else { return nil }
        let tail = line[r.upperBound...]
        let digits = tail.prefix { $0.isNumber }
        return Int(digits)
    }
}
