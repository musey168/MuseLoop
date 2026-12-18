# MuseLoop 桌面 App

MuseLoop 的 macOS 桌面应用。原生 SwiftUI 界面，后端用 CAO 编排多智能体、herdr-core 保活终端。

## 状态

应用骨架已搭起来：SwiftPM 包、品牌配色与图标接入、ad-hoc 签名打包。界面目前只有空壳，后续按复刻清单逐块替换。决策见 `docs/adr/`，术语见 `GLOSSARY.md`。

## 分支

| 分支 | 用途 |
| --- | --- |
| `dev` | 开发分支，默认分支 |
| `stable` | 稳定发布分支，发版时在此打 tag |

## 目录

| 路径 | 内容 |
| --- | --- |
| `app/` | SwiftPM 包：App 源码、检查 runner、Info.plist 模板 |
| `brand/` | MuseLoop 品牌素材包：图标、logo、吉祥物、托盘图标 |
| `docs/adr/` | 架构决策记录 |
| `docs/logging-spec.md` | 日志规范：请求 ID、错误日志四件套、排查手册 |
| `docs/reference/` | CAO 2.5.5 复刻基准与界面文件对照清单 |
| `docs/release/dmg.md` | DMG 安装包：构建、布局校验与产物溯源 |
| `docs/agents/` | 工程技能约定：issue、triage 标签、领域文档 |
| `GLOSSARY.md` | 术语表 |

## 复刻基准

第一版界面在结构与交互上 1:1 复刻 CAO Web UI 2.5.5，视觉与文案用 MuseLoop 品牌。见 `docs/reference/`。

## 开发命令

本机只有 Command Line Tools，没有 XCTest 框架，检查跑在仓库自带的轻量 runner 上（`app/Checks/`）。

| 命令 | 作用 |
| --- | --- |
| `swift run --package-path app --scratch-path .build MuseLoopChecks` | 跑全部检查 |
| `scripts/lint-boundaries.sh` | 模块边界 lint：查循环依赖与越层依赖 |
| `scripts/baseline.sh` | 行为基线：连真实的 cao-server 与 hc 跑冒烟 |
| `scripts/pre-push.sh` | 推送前护栏：lint + 基线，全绿才放行 |
| `scripts/install-hooks.sh` | 把 pre-push 钩子装到本仓库（core.hooksPath） |
| `scripts/package-app.sh` | 打包出 ad-hoc 签名的 `.build/package/MuseLoop.app` |
| `scripts/sync-brand-assets.sh` | 把品牌素材包同步进 App 资源 |

## 开发护栏

模块边界 lint 跑在独立工具包 `tools/boundary-lint/`：循环依赖本身会让 app 包编译失败，
lint 必须能在编译失败时照样报出循环，所以它不依赖 app 包。越层规则写在 `module-boundaries.json`。

行为基线连真实的 `cao-server` 与 `hc`：健康检查、profile、会话、CAO terminal 与 hc terminal 的对应关系、
hc 在线状态、hc 执行真实命令。真实依赖不在场时该条按 `@requires-live` 显式跳过，不做假兜底。

pre-push 钩子在 `scripts/git-hooks/pre-push`，装一次即可：

```bash
scripts/install-hooks.sh
```

## 运行前提

- macOS 13.4 及以上
- codex CLI 已安装并登录；App 自带 `cao-server` 与 `hc`
- `cao-server` 与 herdr-core 由 LaunchAgent 常驻，关窗口不影响 worker

## 许可

Apache-2.0
