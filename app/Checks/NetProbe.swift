import Foundation
import Darwin
import MuseLoopKit

/// 回环端口的探测工具：找空闲端口、看端口上有没有进程在听。
/// 检查用真实 socket 事实，不靠猜。
enum NetProbe {
    /// 找一个当前没人用的本地端口。
    ///
    /// 实现只有一份：MuseLoopKit 的 LoopbackPorts.unusedPort()。
    static func findFreePort() throws -> Int {
        guard let port = LoopbackPorts.unusedPort() else {
            throw CheckFailure("拿不到临时端口")
        }
        return Int(port)
    }

    /// 端口上有没有进程在听。
    static func isPortListening(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }
}
