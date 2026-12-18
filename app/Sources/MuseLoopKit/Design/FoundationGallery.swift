import SwiftUI

/// 共享组件图鉴：15 个组件 × 深浅两套。
///
/// 票 #56：设计底座的离屏渲染入口。每张图 1440×900 点、2 倍像素。
/// 图里只有共享组件本身，组件的颜色全部来自当前主题的 token。
public enum FoundationGallery {
    /// 渲染尺寸（点）。
    public static let width: CGFloat = 1440
    /// 渲染高度（点）。
    public static let height: CGFloat = 900

    /// 要渲染的全部图：15 个组件 × 深浅两套 = 30 张。
    public static func shots() -> [DesignShot] {
        var shots: [DesignShot] = []
        let theme = ThemeCatalog.defaultTheme
        for (index, specimen) in specimens().enumerated() {
            let number = String(format: "%02d", index + 1)
            for mode in [AppearanceMode.dark, .light] {
                let tokens = ThemeTokens.derive(
                    palette: theme.palette(for: mode),
                    mode: mode,
                    themeID: theme.id
                )
                let modeName = mode == .dark ? "深色" : "浅色"
                shots.append(DesignShot(
                    fileName: "foundation-\(number)-\(specimen.name)-\(mode == .dark ? "dark" : "light")",
                    title: "共享组件 \(specimen.name) · \(theme.label) \(modeName)",
                    componentName: specimen.name,
                    mode: mode,
                    keyColorHex: specimen.keyColor(tokens),
                    view: AnyView(
                        canvas(tokens: tokens, title: "\(specimen.name) · \(theme.label) \(modeName)") {
                            specimen.content(tokens)
                        }
                        .environment(\.designTokens, tokens)
                    )
                ))
            }
        }
        return shots
    }

    /// 一个组件的样例。
    private struct Specimen {
        let name: String
        /// 关键元素应该出现的颜色（检查用）。
        let keyColor: (ThemeTokens) -> String
        /// 样例本体。
        let content: (ThemeTokens) -> AnyView
    }

    /// 15 个组件的样例。
    private static func specimens() -> [Specimen] {
        return [
            Specimen(
                name: "card",
                keyColor: ({ tokens in tokens.card }),
                content: { tokens in
                    AnyView(
                        Card(title: "会话 42", icon: "bubble.left.and.bubble.right") {
                            Text("卡片底色是 --card，边框 1px --border，圆角 10px，内边距 16px。")
                                .font(DesignTokens.Typography.font(.body))
                                .tracking(DesignTokens.Typography.tracking(.body))
                                .foregroundColor(Color(designHex: tokens.foreground))
                        }
                    )
                }
            ),
            Specimen(
                name: "status-pill",
                keyColor: ({ tokens in tokens.statusNeedsYou }),
                content: { tokens in
                    AnyView(
                        HStack(spacing: DesignTokens.Spacing.s2) {
                            ForEach(SessionState.allCases) { state in
                                StatusPill(state)
                            }
                        }
                    )
                }
            ),
            Specimen(
                name: "primary-button",
                keyColor: ({ tokens in tokens.primary }),
                content: { tokens in
                    AnyView(PrimaryButton("新建会话", icon: "plus", action: {}))
                }
            ),
            Specimen(
                name: "secondary-button",
                keyColor: ({ tokens in tokens.secondary }),
                content: { tokens in
                    AnyView(SecondaryButton("刷新", icon: "arrow.clockwise", action: {}))
                }
            ),
            Specimen(
                name: "danger-button",
                keyColor: ({ tokens in tokens.destructive }),
                content: { tokens in
                    AnyView(DangerButton("删除 session", icon: "trash", action: {}))
                }
            ),
            Specimen(
                name: "ghost-button",
                keyColor: ({ tokens in tokens.foreground }),
                content: { tokens in
                    AnyView(GhostButton("查看详情", icon: "chevron.right", action: {}))
                }
            ),
            Specimen(
                name: "list-row",
                keyColor: ({ tokens in tokens.statusNeedsYou }),
                content: { tokens in
                    AnyView(
                        VStack(spacing: 0) {
                            ListRow(
                                state: .running,
                                title: "会话 42",
                                profile: "profile: developer",
                                activity: "正在跑 cargo build --release",
                                duration: "12m 04s",
                                waiting: "等你 3m",
                                artifact: "3"
                            )
                            ListRow(
                                state: .readyToReview,
                                title: "会话 41",
                                profile: "profile: reviewer",
                                activity: "产出 3 个文件",
                                duration: "4m 51s",
                                artifact: "2"
                            )
                            ListRow(
                                state: .idle,
                                title: "会话 40",
                                profile: "profile: analyst",
                                activity: "空闲",
                                duration: "1h 02m"
                            )
                        }
                    )
                }
            ),
            Specimen(
                name: "empty-state",
                keyColor: ({ tokens in tokens.foreground }),
                content: { tokens in
                    AnyView(
                        EmptyState(
                            icon: "tray",
                            title: "还没有会话",
                            message: "新建一个会话，把任务派给多个智能体。",
                            action: AnyView(PrimaryButton("新建会话", icon: "plus", action: {}))
                        )
                    )
                }
            ),
            Specimen(
                name: "error-state",
                keyColor: ({ tokens in tokens.destructive }),
                content: { tokens in
                    AnyView(
                        ErrorState(
                            title: "连不上 cao-server",
                            message: "请求超时，没有拿到响应。",
                            statusCode: "HTTP 504 Gateway Timeout",
                            onRetry: {}
                        )
                    )
                }
            ),
            Specimen(
                name: "loading-state",
                keyColor: ({ tokens in tokens.secondary }),
                content: { tokens in
                    AnyView(LoadingState(rowCount: 4))
                }
            ),
            Specimen(
                name: "dialog",
                keyColor: ({ tokens in tokens.popover }),
                content: { tokens in
                    AnyView(
                        Dialog(
                            title: "删除 session",
                            message: "会同时删除它名下的 2 个 terminal。删掉就找不回来了。",
                            icon: "trash",
                            isDestructive: true,
                            confirmTitle: "删除 session",
                            onConfirm: {},
                            onCancel: {}
                        )
                    )
                }
            ),
            Specimen(
                name: "snackbar",
                keyColor: ({ tokens in tokens.statusReady }),
                content: { tokens in
                    AnyView(
                        SnackbarHost {
                            Snackbar("已保存 3 个会话", kind: .success)
                        }
                    )
                }
            ),
            Specimen(
                name: "badge",
                keyColor: ({ tokens in tokens.secondary }),
                content: { tokens in
                    AnyView(
                        HStack(spacing: DesignTokens.Spacing.s2) {
                            Badge(count: 3)
                            Badge(count: 128)
                            Badge(text: "beta")
                            Badge(text: "选中", kind: .primary)
                        }
                    )
                }
            ),
            Specimen(
                name: "tooltip",
                keyColor: ({ tokens in tokens.popover }),
                content: { tokens in
                    AnyView(Tooltip(text: "切换到会话页签", shortcut: "Alt+1", isForcedVisible: true))
                }
            ),
            Specimen(
                name: "section-header",
                keyColor: ({ tokens in tokens.mutedForeground }),
                content: { tokens in
                    AnyView(SectionHeader(title: "Sessions", count: 3))
                }
            ),
        ]
    }

    /// 图鉴画布：标题 + 组件本体。
    private static func canvas<Content: View>(
        tokens: ThemeTokens,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s6) {
            Text(title)
                .font(DesignTokens.Typography.font(.display))
                .tracking(DesignTokens.Typography.tracking(.display))
                .foregroundColor(Color(designHex: tokens.foreground))
            content()
            Spacer(minLength: 0)
        }
        .padding(DesignTokens.Spacing.s6)
        // 铺满渲染器给的尺寸；内容从左上角排起。
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(designHex: tokens.background))
    }
}
