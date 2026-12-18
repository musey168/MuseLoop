import SwiftUI
import AppKit

/// 外壳：原生左侧栏（CAO 的页签，改到左边）+ 中间 WKWebView 承载 CAO 的页面。
///
/// CAO 的全部页面与功能（包括 xterm 终端）由本机正在跑的 cao-server 提供，
/// App 不打包任何后端，也不复刻它的界面——只做导航位置与窗口外壳。
struct CaoWebShell: View {
    /// 侧栏条目：默认按 CAO 的页签顺序；Web 载入后会被真实标签覆盖。
    @State private var tabLabels: [String] = [
        "首页", "配置档案", "智能体", "流程", "设置", "记忆", "工作流", "插件", "工作区"
    ]
    @State private var selectedIndex: Int = {
        // 验收用：MUSELOOP_START_TAB_INDEX=3 直接落在第 4 个页签。
        Int(ProcessInfo.processInfo.environment["MUSELOOP_START_TAB_INDEX"] ?? "0") ?? 0
    }()
    @State private var reloadToken: Int = 0
    @State private var loadError: String?
    @State private var hasLoaded = false

    private let symbols: [String] = [
        "house.fill", "shippingbox.fill", "cpu.fill", "clock.fill",
        "gearshape.fill", "brain.head.profile", "flowchart.fill", "puzzlepiece.fill", "rectangle.split.2x1"
    ]

    /// 把网络错误翻成人话：发生了什么 + 下一步。
    static func describe(_ error: Error, url: URL) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
                return "连不上 \(url.absoluteString)：端口上没有服务在听。cao-server 可能没在跑。"
            case NSURLErrorTimedOut:
                return "连 \(url.absoluteString) 超时了。服务可能卡住了。"
            case NSURLErrorCannotFindHost, NSURLErrorNotConnectedToInternet:
                return "找不到 \(url.absoluteString) 这个地址。"
            default:
                break
            }
        }
        return ns.localizedDescription
    }

    private var baseURL: URL {
        if let raw = ProcessInfo.processInfo.environment["MUSELOOP_CAO_BASE_URL"], let url = URL(string: raw) {
            return url
        }
        if let port = ProcessInfo.processInfo.environment["MUSELOOP_CAO_PORT"], let value = Int(port) {
            return URL(string: "http://127.0.0.1:\(value)") ?? URL(string: "http://127.0.0.1:9889")!
        }
        return URL(string: "http://127.0.0.1:9889")!
    }

    var body: some View {
        NavigationSplitView {
            List(Array(tabLabels.enumerated()), id: \.offset) { index, label in
                HStack(spacing: 10) {
                    Image(systemName: symbols[min(index, symbols.count - 1)])
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 22)
                    Text(label)
                        .font(.system(size: 15, weight: .medium))
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 40)
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selectedIndex == index ? Color.primary.opacity(0.10) : .clear)
                )
                .overlay(alignment: .leading) {
                    if selectedIndex == index {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(Color.accentColor)
                            .frame(width: 3, height: 22)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { selectedIndex = index }
                .tag(index)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 300)
        } detail: {
            ZStack {
                CaoWebView(
                    selectedIndex: $selectedIndex,
                    tabLabels: $tabLabels,
                    baseURL: baseURL,
                    reloadToken: reloadToken,
                    loadError: $loadError,
                    hasLoaded: $hasLoaded
                )
                .opacity(loadError == nil ? 1 : 0)

                if let failure = loadError {
                    // 服务不在就明说，不给一片空白（C 端产品不能假设环境跟自己一样）。
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 28, weight: .regular))
                            .foregroundStyle(.secondary)
                        Text("连不上本机的 cao-server")
                            .font(.system(size: 18, weight: .semibold))
                        Text(failure)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 460)
                        Text("这个 App 不自带后端，它只连你机器上已经装好、正在跑的 cao-server。")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 460)
                        Text("终端里跑一句：cao-server    然后点下面的重试。")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Button {
                            loadError = nil
                            reloadToken += 1
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                        }
                        .controlSize(.large)
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(40)
                }
            }
                .task(id: reloadToken) {
                    // 先自己探一次地址：连不上就立刻说清楚，不等 WebView 的回调（它对「连接被拒」
                    // 有时不给 didFail，只给一片空白）。C 端产品不能假设服务一定在跑。
                    loadError = nil
                    hasLoaded = false
                    do {
                        var request = URLRequest(url: baseURL)
                        request.timeoutInterval = 6
                        let (_, response) = try await URLSession.shared.data(for: request)
                        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                            loadError = "cao-server 回了 HTTP \(http.statusCode)（\(baseURL.absoluteString)）。它可能不是 CAO 的 Web 界面地址。"
                            return
                        }
                    } catch {
                        loadError = Self.describe(error, url: baseURL)
                        return
                    }
                    // 地址通了：再给 WebView 8 秒，载入不完也明说。
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    if !hasLoaded, loadError == nil {
                        loadError = "连上了 \(baseURL.absoluteString)，但界面 8 秒还没载入完。"
                    }
                }
                .navigationTitle(tabLabels[min(selectedIndex, tabLabels.count - 1)])
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            reloadToken += 1
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        .help("重新载入 CAO 界面")

                        Button {
                            NSWorkspace.shared.open(baseURL)
                        } label: {
                            Label("在浏览器打开", systemImage: "safari")
                        }
                        .help("用浏览器打开同一个 CAO 界面")
                    }
                }
        }
    }
}
