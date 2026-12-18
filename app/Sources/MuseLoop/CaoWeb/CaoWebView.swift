import SwiftUI
import WebKit
import AppKit

/// CAO Web 界面的宿主：WKWebView 连本机正在跑的 cao-server（它自己把 Web 界面服务在 /）。
///
/// 做的事只有三件：
/// 1. 载入 http://127.0.0.1:9889/（端口与地址从环境变量取，默认本机）
/// 2. 注入一段 CSS：把 CAO 自己的顶栏页签藏起来（导航改由原生左侧栏负责）
/// 3. 把原生侧栏选中的页签，用 JS 点进 Web 里；并把 Web 里当前选中的页签回传原生
struct CaoWebView: NSViewRepresentable {
    /// 原生侧栏当前选中的页签序号（0 起）。
    @Binding var selectedIndex: Int
    /// 侧栏标签：Web 载入后由真实页签覆盖（保证 1:1，不会因为我们猜错顺序而错位）。
    @Binding var tabLabels: [String]
    /// cao-server 的基地址。
    var baseURL: URL
    /// 重新载入的信号（改了就 reload）。
    var reloadToken: Int
    /// 载入失败时给界面的人话（nil = 正常）。C 端产品不能假设服务一定在跑。
    @Binding var loadError: String?
    /// Web 界面有没有真的载入完成（外壳用它做超时兜底）。
    @Binding var hasLoaded: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.addUserScript(Self.hideTabBarScript)
        controller.addUserScript(Self.reportSelectionScript)
        controller.add(context.coordinator, name: "museloop")

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.websiteDataStore = .default()

        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = false
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.web = web
        web.load(URLRequest(url: baseURL))
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            web.load(URLRequest(url: baseURL))
            return
        }
        if context.coordinator.lastSelectedIndex != selectedIndex {
            context.coordinator.lastSelectedIndex = selectedIndex
            let js = "window.museloopSelectTab && window.museloopSelectTab(\(selectedIndex));"
            web.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    /// CAO 的页签在 DOM 里是英文键名，界面正文是中文；侧栏跟界面一致用中文。
    static func chineseLabel(for raw: String) -> String {
        let map: [String: String] = [
            "Home": "首页",
            "Profiles": "配置档案",
            "Agents": "智能体",
            "Flows": "流程",
            "Settings": "设置",
            "Memory": "记忆",
            "Workflows": "工作流",
            "Plugins": "插件",
            "Workspace": "工作区"
        ]
        return map[raw] ?? raw
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: CaoWebView
        weak var web: WKWebView?
        var lastSelectedIndex: Int = -1
        var lastReloadToken: Int = 0

        init(_ parent: CaoWebView) { self.parent = parent }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "museloop" else { return }
            guard let body = message.body as? [String: Any] else { return }
            if let labels = body["labels"] as? [String], !labels.isEmpty {
                let localized = labels.map { CaoWebView.chineseLabel(for: $0) }
                if localized != parent.tabLabels {
                    parent.tabLabels = localized
                }
            }
            if let index = body["selectedIndex"] as? Int, index >= 0 {
                lastSelectedIndex = index
                if parent.selectedIndex != index {
                    parent.selectedIndex = index
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            // 注意：这里**不能**清 loadError。预检（URLSession 探活）可能先失败并写好错误，
            // 之后 WebView 才回调 didStart，清掉就把「连不上」的说明抹了。
            parent.hasLoaded = false
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            parent.loadError = Self.describe(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.loadError = Self.describe(error)
        }

        /// 把网络错误翻成人话：发生了什么 + 下一步。
        static func describe(_ error: Error) -> String {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain {
                switch ns.code {
                case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
                    return "连不上 cao-server（\(ns.localizedDescription)）。它可能没在跑，或者端口不对。"
                case NSURLErrorTimedOut:
                    return "连 cao-server 超时了。它可能卡住了。"
                case NSURLErrorNotConnectedToInternet, NSURLErrorCannotFindHost:
                    return "找不到 cao-server 的地址。"
                default:
                    break
                }
            }
            return ns.localizedDescription
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.hasLoaded = true
            // 载入完成后把原生当前选中的页签点进去。
            let js = "window.museloopSelectTab && window.museloopSelectTab(\(parent.selectedIndex));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    /// 藏掉 CAO 的顶栏页签条（导航由原生左侧栏负责）。
    static let hideTabBarScript: WKUserScript = {
        let css = """
        nav[role="tablist"] { display: none !important; }
        div:has(> div > nav[role="tablist"]) { display: none !important; }
        """
        let js = """
        (function () {
          var style = document.createElement('style');
          style.id = 'museloop-injected';
          style.textContent = \(css.jsQuoted);
          (document.head || document.documentElement).appendChild(style);
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
    }()

    /// 把 Web 里当前选中的页签序号回传原生，并提供原生 → Web 的切页签函数。
    static let reportSelectionScript: WKUserScript = {
        let js = """
        (function () {
          function tabs() { return Array.prototype.slice.call(document.querySelectorAll('nav[role="tablist"] button[role="tab"]')); }
          window.museloopSelectTab = function (index) {
            var list = tabs();
            if (!list.length) { return false; }
            var target = list[Math.max(0, Math.min(index, list.length - 1))];
            if (target) { target.click(); return true; }
            return false;
          };
          function labels() {
            return tabs().map(function (b) {
              // 页签里可能带一个计数徽章（Agents 1），标签只要文字部分。
              return (b.textContent || '').trim().replace(/[0-9]+$/, '').trim();
            });
          }
          function report() {
            var list = tabs();
            if (!list.length) { return; }
            var selected = -1;
            for (var i = 0; i < list.length; i++) {
              if (list[i].getAttribute('aria-selected') === 'true') { selected = i; break; }
            }
            window.webkit.messageHandlers.museloop.postMessage({
              selectedIndex: selected,
              labels: labels()
            });
          }
          var observer = new MutationObserver(report);
          function start() {
            var nav = document.querySelector('nav[role="tablist"]');
            if (nav) { observer.observe(nav, { subtree: true, attributes: true, childList: true }); report(); }
            else { setTimeout(start, 200); }
          }
          start();
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
    }()
}

private extension String {
    /// 把字符串变成能安全放进 JS 的字面量。
    var jsQuoted: String {
        let data = try? JSONSerialization.data(withJSONObject: [self], options: [])
        guard let data, let json = String(data: data, encoding: .utf8) else { return "\"\"" }
        return String(json.dropFirst().dropLast())
    }
}
