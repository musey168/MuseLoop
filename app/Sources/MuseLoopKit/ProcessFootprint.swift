import Foundation

/// 进程自己的内存读数（票 #8）。
///
/// 口径用 Mach 的 task_info 取 phys_footprint：这是 macOS 上「这个进程实际占了
/// 多少物理内存」的标准口径，比 RSS 更贴近真实占用（RSS 把共享页也算进去了）。
/// 取不到就返回 nil，不编数字。
public enum ProcessFootprint {
    /// 当前进程的物理内存占用（字节）。取不到返回 nil。
    public static func currentBytes() -> Int? {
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

    /// 当前进程的常驻集大小（字节）。取不到返回 nil。
    public static func residentBytes() -> Int? {
        var info = task_basic_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_basic_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_BASIC_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(info.resident_size)
    }
}
