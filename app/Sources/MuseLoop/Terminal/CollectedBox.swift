import Foundation

/// 跨线程传自检结果用的小盒子（自检进程里只传一次）。
final class CollectedBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: TerminalSelfCheck.Collected?

    func store(_ value: TerminalSelfCheck.Collected) {
        lock.lock()
        storage = value
        lock.unlock()
    }

    var value: TerminalSelfCheck.Collected? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
