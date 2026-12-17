import AppKit
import SwiftUI

/// 只读的文本显示块：输出查看器用它显示原始输出。
///
/// 为什么不用 SwiftUI 的 Text：几 MB 的文字交给 Text 会让主线程做很久的
/// 排版。NSTextView 自己有惰性排版与滚动，几 MB 也不卡。
struct OutputTextView: NSViewRepresentable {
    /// 要显示的文字。
    let text: String
    /// 文字颜色。
    let textColor: NSColor
    /// 背景颜色。
    let backgroundColor: NSColor

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.textContainer?.widthTracksTextView = true
        textView.font = NSFont(name: "Menlo", size: 12)
            ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = textColor
        textView.backgroundColor = backgroundColor
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.string = text
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        textView.textColor = textColor
        textView.backgroundColor = backgroundColor
        // 内容没变就别重设：重设会把滚动位置弹回顶部。
        if textView.string != text {
            textView.string = text
        }
    }
}
