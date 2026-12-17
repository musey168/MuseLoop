import Foundation

/// CAO 的终端文字记录（GET /terminals/{id}/output）。
///
/// 用途：重开 App 时把画面看回来。首选是 herdr-core 的屏幕回看
/// （TerminalSnapshotRestorer），这个是兜底 —— CAO 服务端把 tmux 的
/// 历史内容抽成文本，格式没有 hc 屏幕准，但服务端在场时总有一份。
public struct CAOTerminalTranscriptClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一个 terminal 的文字记录。
    ///
    /// - Throws: CAOError（服务端回了非 2xx）或 OperationError（连不上）。
    public func fetch(terminalID: String) throws -> String {
        let result = try client.get("/terminals/" + terminalID + "/output")
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "读 CAO terminal " + terminalID + " 的文字记录",
                usage: "GET /terminals/{id}/output 返回一个 JSON 对象，里面有 output 与 mode",
                nextStep: "确认 cao-server 版本支持 /terminals/{id}/output",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return object["output"] as? String ?? ""
    }
}
