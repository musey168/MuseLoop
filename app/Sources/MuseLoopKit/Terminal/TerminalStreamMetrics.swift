import Foundation

/// 终端流的一段测量结果：帧率、字节吞吐、单帧大小。
///
/// 票 #17 用它把「终端流跑多快」变成可复算的数字。
/// 这里只做纯计算，不碰网络与进程：谁测出来的数字不重要，重要的是口径统一。
public struct TerminalStreamMetrics: Equatable, Sendable {
    /// 收到的帧数。
    public let frameCount: Int
    /// 收到的字节总数。
    public let totalBytes: Int
    /// 这段流的时长（秒）。
    public let duration: TimeInterval
    /// 单帧最大字节数。
    public let maxFrameBytes: Int

    public init(frameCount: Int, totalBytes: Int, duration: TimeInterval, maxFrameBytes: Int) {
        self.frameCount = frameCount
        self.totalBytes = totalBytes
        self.duration = duration
        self.maxFrameBytes = maxFrameBytes
    }

    /// 帧率：每秒收到多少帧。
    public var framesPerSecond: Double {
        guard duration > 0 else { return 0 }
        return Double(frameCount) / duration
    }

    /// 字节吞吐：每秒收到多少字节。
    public var bytesPerSecond: Double {
        guard duration > 0 else { return 0 }
        return Double(totalBytes) / duration
    }

    /// 单帧平均字节数。
    public var meanFrameBytes: Double {
        guard frameCount > 0 else { return 0 }
        return Double(totalBytes) / Double(frameCount)
    }

    /// 一行人话摘要，给检查输出与测量报告用。
    public var summary: String {
        String(
            format: "%d 帧 / %d 字节 / %.2f 秒 → %.1f 帧每秒，%.1f KB 字节每秒，单帧平均 %.0f 字节，最大 %d 字节",
            frameCount,
            totalBytes,
            duration,
            framesPerSecond,
            bytesPerSecond / 1024,
            meanFrameBytes,
            maxFrameBytes
        )
    }
}

/// 一组「输入到画面」延迟样本的统计量。
///
/// 口径：从把输入帧交给 WebSocket 客户端，到收到含该输入的字节为止。
/// 这条链路上有服务端批量成帧的时间，所以它是「用户能感觉到」的那一段，
/// 不是纯粹的本地渲染耗时。
public struct TerminalLatencyStats: Equatable, Sendable {
    /// 样本（毫秒），按采样顺序。
    public let samples: [Double]

    public init(samples: [Double]) {
        self.samples = samples
    }

    /// 最小值（毫秒）。
    public var minimum: Double { samples.min() ?? 0 }
    /// 中位数（毫秒）。
    public var median: Double { percentile(0.5) }
    /// 95 分位（毫秒）。
    public var p95: Double { percentile(0.95) }
    /// 最大值（毫秒）。
    public var maximum: Double { samples.max() ?? 0 }

    /// 分位数（线性插值，样本为空时返回 0）。
    public func percentile(_ fraction: Double) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sorted = samples.sorted()
        if sorted.count == 1 { return sorted[0] }
        let position = fraction * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, sorted.count - 1)
        let weight = position - Double(lower)
        return sorted[lower] * (1 - weight) + sorted[upper] * weight
    }

    /// 一行人话摘要。
    public var summary: String {
        guard !samples.isEmpty else { return "没有样本" }
        return String(
            format: "n=%d，中位 %.0f ms，p95 %.0f ms，最小 %.0f ms，最大 %.0f ms",
            samples.count,
            median,
            p95,
            minimum,
            maximum
        )
    }
}

/// 进程自身的内存读数。
///
/// 用 Mach 的 task_info 取 phys_footprint：这是 macOS 上 App 自己的内存口径
///（比 RSS 更贴近「这台机器实际占了多少」）。取不到就返回 nil，不编数字。
public enum ProcessMemory {
    /// 当前进程的物理内存占用（字节）。取不到返回 nil。
    public static func footprintBytes() -> Int? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(info.phys_footprint)
    }

    /// 把字节数说成人话（MB）。
    public static func megabytes(_ bytes: Int?) -> String {
        guard let bytes else { return "未知" }
        return String(format: "%.1f MB", Double(bytes) / 1024 / 1024)
    }
}
