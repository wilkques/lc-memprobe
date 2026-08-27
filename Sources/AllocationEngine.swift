import Foundation
import UIKit

final class AllocationEngine: ObservableObject {

    // 即時數字
    @Published private(set) var allocatedMB = 0
    @Published private(set) var footprintMB = 0
    @Published private(set) var availableMB: Int?
    @Published private(set) var limitEstimateMB: Int?
    @Published private(set) var isRunning = false
    @Published private(set) var status = "待命"
    @Published private(set) var recentLines: [String] = []

    // 可調參數
    @Published var chunkMB = 128
    @Published var delayMS = 700.0
    @Published var touchPages = true

    private var blocks: [UnsafeMutableRawPointer] = []      // 只在 workQueue 上碰
    private let workQueue = DispatchQueue(label: "dev.cyril.memprobe.alloc")
    private var work: DispatchWorkItem?

    init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let fp = MemoryProbe.mb(MemoryProbe.physFootprintBytes())
            RunLog.shared.append("MEMWARN total=\(self.allocatedMB)MB footprint=\(fp)MB")
            self.status = "⚠️ 收到系統 memory warning"
            self.push("⚠️ memory warning @ \(self.allocatedMB) MB")
        }
        refreshMetrics()
        RunLog.shared.append(
            "APP LAUNCH device=\(MemoryProbe.deviceModel) ios=\(MemoryProbe.osVersion) "
          + "ram=\(MemoryProbe.mb(MemoryProbe.physicalMemoryBytes))MB "
          + "footprint=\(MemoryProbe.mb(MemoryProbe.physFootprintBytes()))MB "
          + "avail=\(MemoryProbe.availableBytes().map { String(MemoryProbe.mb($0)) } ?? "n/a")MB "
          + "lc=\(MemoryProbe.looksLikeLiveContainer)"
        )
    }

    // MARK: - 控制

    func start() {
        guard !isRunning else { return }
        isRunning = true
        status = "配置中…"
        let chunk = chunkMB
        let delay = delayMS
        let touch = touchPages

        RunLog.shared.append(
            "RUN START chunk=\(chunk)MB delay=\(Int(delay))ms touch=\(touch) "
          + "avail=\(MemoryProbe.availableBytes().map { String(MemoryProbe.mb($0)) } ?? "n/a")MB"
        )

        var item: DispatchWorkItem!
        item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            while !item.isCancelled {
                let bytes = chunk * 1024 * 1024
                guard let p = malloc(bytes) else {
                    let total = self.blocks.count * chunk
                    RunLog.shared.append("MALLOC-NULL total=\(total)MB")
                    DispatchQueue.main.async {
                        self.status = "malloc 回傳 NULL(位址空間耗盡,非 jetsam)"
                        self.isRunning = false
                        self.push("⛔️ malloc NULL @ \(total) MB")
                    }
                    return
                }
                // 關鍵:寫髒每一頁,否則不算 resident、不計入 phys_footprint
                if touch { memset(p, 0xA5, bytes) }

                self.blocks.append(p)
                let total = self.blocks.count * chunk
                let fp = MemoryProbe.mb(MemoryProbe.physFootprintBytes())
                let av = MemoryProbe.availableBytes().map { MemoryProbe.mb($0) }

                RunLog.shared.append(
                    "ALLOC total=\(total)MB footprint=\(fp)MB avail=\(av.map(String.init) ?? "n/a")MB"
                )
                RunLog.shared.recordHighWater(totalMB: total, footprintMB: fp)

                DispatchQueue.main.async {
                    self.allocatedMB = total
                    self.footprintMB = fp
                    self.availableMB = av
                    if let av { self.limitEstimateMB = fp + av }
                    self.push("+\(chunk) MB → 累計 \(total) MB｜footprint \(fp) MB｜剩餘 \(av.map(String.init) ?? "n/a") MB")
                }

                Thread.sleep(forTimeInterval: delay / 1000.0)
            }
        }
        work = item
        workQueue.async(execute: item)
    }

    func stop() {
        work?.cancel()
        RunLog.shared.append("RUN STOP manual total=\(allocatedMB)MB footprint=\(footprintMB)MB")
        isRunning = false
        status = "已暫停(記憶體仍持有)"
    }

    func releaseAll() {
        work?.cancel()
        workQueue.async { [weak self] in
            guard let self else { return }
            for p in self.blocks { free(p) }
            self.blocks.removeAll()
            RunLog.shared.append("RELEASE ALL")
            DispatchQueue.main.async {
                self.allocatedMB = 0
                self.isRunning = false
                self.status = "已全部釋放"
                self.push("♻️ 已釋放全部記憶體")
                self.refreshMetrics()
            }
        }
    }

    func refreshMetrics() {
        let fp = MemoryProbe.mb(MemoryProbe.physFootprintBytes())
        let av = MemoryProbe.availableBytes().map { MemoryProbe.mb($0) }
        footprintMB = fp
        availableMB = av
        if let av { limitEstimateMB = fp + av }
    }

    private func push(_ s: String) {
        recentLines.append(s)
        if recentLines.count > 300 { recentLines.removeFirst(recentLines.count - 300) }
    }
}
