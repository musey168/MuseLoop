import Foundation

/// 检查失败时抛出的错误，携带一句人话说明。
struct CheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// 轻量检查 runner：本机只有 Command Line Tools，跑不了 XCTest，
/// swift-testing 在这套环境里也发现不到用例，所以自带一个最小 runner。
/// 约定：一条检查 = 一个公开接口上能观察到的行为，跑的是真实产物，不做 mock。
final class CheckRunner {
    private var passed = 0
    private var skipped: [String] = []
    private var failures: [String] = []

    /// 跑一条检查，失败时记录原因但不中断，方便一次看到全部结果。
    func check(_ name: String, _ body: () throws -> Void) {
        do {
            try body()
            passed += 1
            print("PASS  \(name)")
        } catch {
            let message = "\(error)"
            failures.append("\(name)：\(message)")
            print("FAIL  \(name)：\(message)")
        }
    }

    /// 跑一条异步检查：给带 await 的检查用（例如协调器这类异步接口）。
    /// 失败时同样记录原因但不中断。
    func checkAsync(_ name: String, _ body: @escaping () async throws -> Void) {
        let semaphore = DispatchSemaphore(value: 0)
        let result = ResultBox()
        Task {
            do {
                try await body()
                result.succeed()
            } catch {
                result.fail("\(error)")
            }
            semaphore.signal()
        }
        semaphore.wait()
        if let message = result.message {
            failures.append("\(name)：\(message)")
            print("FAIL  \(name)：\(message)")
        } else {
            passed += 1
            print("PASS  \(name)")
        }
    }

    /// 跳过一条检查：跑不了真实依赖的用例显式 skip，不当失败。
    func skip(_ name: String, _ reason: String) {
        skipped.append(name)
        print("SKIP  \(name)：\(reason)")
    }

    /// 汇总结果并返回进程退出码。
    func report() -> Int32 {
        print("")
        if failures.isEmpty {
            print("全部通过：\(passed) 条" + (skipped.isEmpty ? "" : "，跳过 \(skipped.count) 条"))
            return 0
        }
        print("失败 \(failures.count) 条，通过 \(passed) 条" + (skipped.isEmpty ? "" : "，跳过 \(skipped.count) 条"))
        for failure in failures {
            print("  - \(failure)")
        }
        return 1
    }
}

/// 跨线程传递异步检查的结果。
final class ResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var failure: String?

    var message: String? {
        lock.lock()
        defer { lock.unlock() }
        return failure
    }

    func succeed() {
        lock.lock()
        defer { lock.unlock() }
        failure = nil
    }

    func fail(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        failure = message
    }
}

/// 断言条件为真，失败时抛出带说明的错误。
func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition {
        throw CheckFailure(message())
    }
}

/// 断言两个值相等，失败时把两边都打出来。
func requireEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String) throws {
    if actual != expected {
        throw CheckFailure("\(label)：实际 \(actual)，期望 \(expected)")
    }
}
