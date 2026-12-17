# MuseLoop 桌面 App

MuseLoop 的 macOS 桌面应用。原生 SwiftUI 界面，后端用 CAO 编排多智能体、herdr-core 保活终端。

## 状态

设计已定，代码未开始。决策见 `docs/adr/`，术语见 `GLOSSARY.md`。

## 分支

| 分支 | 用途 |
| --- | --- |
| `dev` | 开发分支，默认分支 |
| `stable` | 稳定发布分支，发版时在此打 tag |

## 目录

| 路径 | 内容 |
| --- | --- |
| `app/` | SwiftPM 包，代码开始后创建 |
| `brand/` | MuseLoop 品牌素材包：图标、logo、吉祥物、托盘图标 |
| `docs/adr/` | 架构决策记录 |
| `docs/reference/` | CAO 2.5.5 复刻基准与界面文件对照清单 |
| `docs/agents/` | 工程技能约定：issue、triage 标签、领域文档 |
| `GLOSSARY.md` | 术语表 |

## 复刻基准

第一版界面在结构与交互上 1:1 复刻 CAO Web UI 2.5.5，视觉与文案用 MuseLoop 品牌。见 `docs/reference/`。

## 运行前提

- macOS 13.4 及以上
- codex CLI 已安装并登录；App 自带 `cao-server` 与 `hc`
- `cao-server` 与 herdr-core 由 LaunchAgent 常驻，关窗口不影响 worker

## 许可

Apache-2.0
