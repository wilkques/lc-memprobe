import Foundation
import Darwin
import UIKit

enum MemoryProbe {

    // MARK: - phys_footprint(jetsam 實際判定用的數字)

    static func physFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let kr = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return UInt64(info.phys_footprint)
    }

    // MARK: - os_proc_available_memory()(距離 jetsam 上限還剩多少)
    // os/proc.h 不在 Swift 的 os module 裡,用 dlsym 動態解析避免 bridging header。

    private static let availFn: (@convention(c) () -> Int)? = {
        guard let handle = dlopen(nil, RTLD_NOW),
              let sym = dlsym(handle, "os_proc_available_memory") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) () -> Int).self)
    }()

    static var availableAPIPresent: Bool { availFn != nil }

    static func availableBytes() -> UInt64? {
        guard let fn = availFn else { return nil }
        let v = fn()
        return v > 0 ? UInt64(v) : nil
    }

    /// 推估的 jetsam 上限 = 目前 footprint + 還剩多少
    static func estimatedLimitBytes() -> UInt64? {
        guard let avail = availableBytes() else { return nil }
        return physFootprintBytes() + avail
    }

    // MARK: - 裝置 / 環境

    static var physicalMemoryBytes: UInt64 { ProcessInfo.processInfo.physicalMemory }

    static var deviceModel: String {
        var sys = utsname()
        uname(&sys)
        // Mirror 走法最安全,不用猜 _SYS_NAMELEN 在 Swift 的型別
        return Mirror(reflecting: sys.machine).children.reduce(into: "") { acc, el in
            guard let v = el.value as? Int8, v != 0 else { return }
            acc.append(Character(UnicodeScalar(UInt8(v))))
        }
    }

    static var osVersion: String { UIDevice.current.systemVersion }
    static var bundleID: String { Bundle.main.bundleIdentifier ?? "?" }
    static var bundlePath: String { Bundle.main.bundlePath }

    /// 判斷是不是跑在 LiveContainer 裡(啟發式,不保證;畫面同時秀原始證據讓人肉判斷)
    static var looksLikeLiveContainer: Bool {
        let env = ProcessInfo.processInfo.environment
        if env.keys.contains(where: { $0.hasPrefix("LC_") }) { return true }
        if bundlePath.localizedCaseInsensitiveContains("livecontainer") { return true }
        if (env["HOME"] ?? "").localizedCaseInsensitiveContains("livecontainer") { return true }
        return false
    }

    static var envEvidence: String {
        let env = ProcessInfo.processInfo.environment
        let interesting = env.filter { $0.key.hasPrefix("LC_") || $0.key == "HOME" || $0.key == "CFFIXED_USER_HOME" }
        let lines = interesting.map { "\($0.key)=\($0.value)" }.sorted()
        return ([ "bundleID=\(bundleID)", "bundlePath=\(bundlePath)" ] + lines).joined(separator: "\n")
    }

    // MARK: - 格式化

    static func mb(_ bytes: UInt64) -> Int { Int(bytes / (1024 * 1024)) }

    static func gbText(_ bytes: UInt64) -> String {
        String(format: "%.2f GB", Double(bytes) / 1_073_741_824.0)
    }

    static func mbText(_ mb: Int?) -> String {
        guard let mb else { return "n/a" }
        return "\(mb) MB (\(String(format: "%.2f", Double(mb) / 1024.0)) GB)"
    }
}
