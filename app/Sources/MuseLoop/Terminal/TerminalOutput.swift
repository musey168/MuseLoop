import Foundation
import Combine

/// 终端字节的缓冲区：WebSocket 收包线程往里写，界面线程从里面取走喂给终端视图。
///
/// 为什么要这一层：
/// - 收包线程不是主线程，不能直接碰 AppKit 视图；
/// - 每次都把整块字节重新发布给 SwiftUI 会造成 O(n²) 的拷贝，所以这里只发布一个版本号，
///   真正的数据由界面线程来取。
final class TerminalOutput: ObservableObject {
    /// 版本号：每有一批新字节就加一，SwiftUI 靠它知道该刷新画面了。
    @Published private(set) var version: Int = 0

    private var buffer: [UInt8] = []
    /// 从建立连接到现在一共收到多少字节。
    private var bytes: Int = 0
    private let lock = NSLock()

    /// 收包线程调用：追加一批字节并通知界面。
    func append(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        lock.lock()
        buffer.append(contentsOf: bytes)
        self.bytes += bytes.count
        lock.unlock()
        version &+= 1
    }

    /// 收到过的字节总数（跨线程读，用锁保护）。
    var totalBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return bytes
    }

    /// 界面线程调用：取走目前累积的字节。
    func drain() -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        let bytes = buffer
        buffer.removeAll(keepingCapacity: true)
        return bytes
    }
}
