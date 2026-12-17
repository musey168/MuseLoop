import Foundation

/// 断线重连的节奏：等多久再连下一次。
///
/// 为什么要有退避：服务端每接一次终端 WebSocket 都会起一个新的 tmux attach 进程，
/// 一排终端同时断线时同时重连会把服务端打爆。所以间隔要指数增长，并且封顶。
///
/// 还要有抖动：否则所有终端都在同一个时刻重连，等于没有退避。
/// 抖动用注入的方式给（jitter 属于 0...1），这样检查里能算出确定的结果。
public struct TerminalReconnectPolicy: Equatable, Sendable {
    /// 第一次重连前的等待秒数。
    public var baseDelay: TimeInterval
    /// 等待秒数的上限。
    public var maxDelay: TimeInterval
    /// 每重连一次，等待乘以这个倍数。
    public var multiplier: Double
    /// 抖动比例：0.25 表示实际等待在「算出来的值 ±25%」之间浮动。
    public var jitterRatio: Double
    /// 最多重连几次；0 表示不限制。
    public var maxAttempts: Int
    /// 心跳间隔秒数：多久发一次 ping 探活。
    public var pingInterval: TimeInterval
    /// 等 pong 的超时秒数：超过就算这条连接是死的（静默失败的一种）。
    public var pongTimeout: TimeInterval
    /// 画面停滞多久算「没新画面了」（秒）。agent 空闲时不发字节，所以这只是提示，不是错误。
    public var stallThreshold: TimeInterval

    public init(
        baseDelay: TimeInterval = 0.5,
        maxDelay: TimeInterval = 5.0,
        multiplier: Double = 2.0,
        jitterRatio: Double = 0.25,
        maxAttempts: Int = 0,
        pingInterval: TimeInterval = 15.0,
        pongTimeout: TimeInterval = 10.0,
        stallThreshold: TimeInterval = 120.0
    ) {
        self.baseDelay = baseDelay
        self.maxDelay = maxDelay
        self.multiplier = multiplier
        self.jitterRatio = jitterRatio
        self.maxAttempts = maxAttempts
        self.pingInterval = pingInterval
        self.pongTimeout = pongTimeout
        self.stallThreshold = stallThreshold
    }

    /// 常规节奏：半秒起步，指数增长，5 秒封顶。
    public static let standard = TerminalReconnectPolicy()

    /// 第 attempt 次重连要等多久秒（attempt 从 1 起）。
    ///
    /// - Parameter jitter: 0...1 的随机数，0 表示不加抖动，0.5 表示取中间值。
    public func delay(forAttempt attempt: Int, jitter: Double = 0) -> TimeInterval {
        let step = max(1, attempt)
        let raw = baseDelay * pow(multiplier, Double(step - 1))
        let capped = min(raw, maxDelay)
        guard jitterRatio > 0 else { return capped }
        let clamped = min(max(jitter, 0), 1)
        // jitter=0 得到 1 - ratio；jitter=1 得到 1 + ratio；中间线性插值。
        let factor = (1.0 - jitterRatio) + 2.0 * jitterRatio * clamped
        return capped * factor
    }

    /// 第 attempt 次重连之后还允不允许再试。
    public func allowsRetry(attempt: Int) -> Bool {
        guard maxAttempts > 0 else { return true }
        return attempt <= maxAttempts
    }
}

/// 连接活性看门狗：记着最后一次「确认活着」的时间。
///
/// 「连接还在」不等于「连接能用」：TCP 半开、代理把连接挂着不发数据，都会让
/// 界面看着一切正常、实际什么都不动。这就是典型的静默失败：不报错，也不掉线。
/// 看门狗只做一件事：超过阈值没确认活着，就判定这条连接死了，交给上层重连。
public struct TerminalLivenessWatchdog {
    /// 最后一次确认活着的时间（秒）。
    public private(set) var lastAliveAt: TimeInterval
    /// 确认活着的次数。
    public private(set) var aliveCount: Int

    public init(now: TimeInterval = 0) {
        self.lastAliveAt = now
        self.aliveCount = 0
    }

    /// 收到 pong 或收到字节：这条连接活着。
    public mutating func recordAlive(at now: TimeInterval) {
        lastAliveAt = now
        aliveCount += 1
    }

    /// 现在这条连接是不是已经死了（超过 timeout 没确认活着）。
    public func isDead(now: TimeInterval, timeout: TimeInterval) -> Bool {
        (now - lastAliveAt) > timeout
    }
}

/// 「画面停滞」的判定：连接还活着，但很久没有新字节。
///
/// 这跟连接死了不是一回事：agent 空闲时本来就不产生输出。
/// 所以这里只给提示，不当成错误，也不触发重连。
public struct TerminalStallDetector {
    /// 最后一次收到字节的时间（秒）。
    public private(set) var lastByteAt: TimeInterval
    /// 收到过字节的次数。
    public private(set) var byteCount: Int

    public init(now: TimeInterval = 0) {
        self.lastByteAt = now
        self.byteCount = 0
    }

    /// 收到一批字节。
    public mutating func recordBytes(at now: TimeInterval) {
        lastByteAt = now
        byteCount += 1
    }

    /// 画面是不是停滞了（超过 threshold 没新字节）。
    public func isStalled(now: TimeInterval, threshold: TimeInterval) -> Bool {
        (now - lastByteAt) > threshold
    }
}
