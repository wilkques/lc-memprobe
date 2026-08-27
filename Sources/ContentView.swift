import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var engine = AllocationEngine()
    @State private var showFullLog = false
    @State private var showDeviceEvidence = false
    @State private var copiedFeedback = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    answerCard
                    previousRunCard
                    deviceCard
                    controlCard
                    gaugeCard
                    logCard
                }
                .padding()
            }
            .navigationTitle("MemProbe")
        }
        // 回前景時刷新(LiveContainer 切換 app 後數字才會對)
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didBecomeActiveNotification)) { _ in
            engine.refreshMetrics()
        }
        .sheet(isPresented: $showFullLog) {
            ScrollView {
                Text(RunLog.shared.readAll())
                    .font(.system(.caption, design: .monospaced))
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - ① 主答案卡

    private var limitGB: Double? {
        engine.limitEstimateMB.map { Double($0) / 1024.0 }
    }

    private var verdict: (text: String, color: Color) {
        guard let g = limitGB else { return ("無法讀取(os_proc_available_memory 不可用)", .gray) }
        if g < 2.0 { return ("🔴 不可行:連 Gemma E2B 都塞不下", .red) }
        if g < 3.5 { return ("🟡 勉強:只有最小模型有機會,無餘裕", .orange) }
        return ("🟢 可行:E2B / Qwen 4B 都有空間", .green)
    }

    private var answerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("推估 jetsam 上限")
                .font(.headline)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(limitGB.map { String(format: "%.2f GB", $0) } ?? "n/a")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                Spacer()
                Circle()
                    .fill(verdict.color)
                    .frame(width: 20, height: 20)
            }
            Text(verdict.text)
                .font(.subheadline)
                .foregroundStyle(verdict.color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    // MARK: - ② 上一輪結果卡

    private var previousRunCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("上一輪結果").font(.headline)
            Text(RunLog.shared.previousRunSummary)
                .font(.subheadline)
            if let hw = RunLog.shared.allTimeHighWater {
                Text("歷史最高水位:\(hw.totalMB) MB(footprint \(hw.footprintMB) MB)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    // MARK: - ③ 裝置 / 環境卡

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("裝置 / 環境").font(.headline)
            Text("機型:\(MemoryProbe.deviceModel)")
            Text("iOS:\(MemoryProbe.osVersion)")
            Text("實體 RAM:\(MemoryProbe.gbText(MemoryProbe.physicalMemoryBytes))")
            Text("偵測到 LiveContainer:\(MemoryProbe.looksLikeLiveContainer ? "是" : "否(啟發式判斷,不保證)")")

            Button(showDeviceEvidence ? "收起原始證據" : "展開原始證據") {
                showDeviceEvidence.toggle()
            }
            .font(.caption)

            if showDeviceEvidence {
                Text(MemoryProbe.envEvidence)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    // MARK: - ④ 控制卡

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("控制").font(.headline)

            Picker("Chunk 大小", selection: $engine.chunkMB) {
                Text("64 MB").tag(64)
                Text("128 MB").tag(128)
                Text("256 MB").tag(256)
            }
            .pickerStyle(.segmented)
            .disabled(engine.isRunning)

            VStack(alignment: .leading) {
                Text("配置間隔:\(Int(engine.delayMS)) ms")
                Slider(value: $engine.delayMS, in: 200...2000, step: 100)
                    .disabled(engine.isRunning)
            }

            Toggle("寫入頁面(memset,避免虛擬位址假陽性)", isOn: $engine.touchPages)
                .disabled(engine.isRunning)
                .font(.caption)

            Text("⚠️ 關掉「寫入頁面」的話 malloc 只拿到虛擬位址,不計入 phys_footprint,會看到「配置到 20GB 都沒事」的假結果——這個開關留著就是給你對照用的,正式測試請保持開啟。")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack {
                Button(engine.isRunning ? "暫停" : "開始配置") {
                    engine.isRunning ? engine.stop() : engine.start()
                }
                .buttonStyle(.borderedProminent)

                Button("釋放全部") { engine.releaseAll() }
                    .buttonStyle(.bordered)
            }

            Text(engine.status).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    // MARK: - ⑤ 即時儀表

    private var gaugeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("即時儀表").font(.headline)

            HStack {
                gaugeStat(label: "已配置", value: "\(engine.allocatedMB) MB")
                gaugeStat(label: "footprint", value: "\(engine.footprintMB) MB")
                gaugeStat(label: "剩餘", value: engine.availableMB.map { "\($0) MB" } ?? "n/a")
            }

            if let limit = engine.limitEstimateMB, limit > 0 {
                ProgressView(value: min(Double(engine.footprintMB) / Double(limit), 1.0))
                    .tint(verdict.color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    private func gaugeStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(.body, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - ⑥ Log 區

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Log").font(.headline)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(engine.recentLines.reversed().enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)

            HStack {
                Button(copiedFeedback ? "已複製" : "複製完整 log") {
                    UIPasteboard.general.string = RunLog.shared.readAll()
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedFeedback = false }
                }
                Button("顯示完整 log") { showFullLog = true }
                Button("清除 log", role: .destructive) { RunLog.shared.clear() }
            }
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }
}
