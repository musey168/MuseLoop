# MuseLoop 品牌层（亮色 + 中文）

只做两件事：换颜色、换语言。不改 CAO 源码。

| 文件 | 说明 |
| --- | --- |
| `apply.sh` | 唯一入口：按 CAO 当前构建产物生成颜色层 → 复制进 CAO 的 `web_ui` → 改 `index.html`（标题 / lang / 引用，带 `?v=` 版本戳）→ 重启 `cao-server` |
| `museloop-i18n.js` | 语言层：字典 + DOM 观察器，整段精确匹配才替换，终端与代码块跳过 |
| `museloop-light.css` | 颜色层：由 `apply.sh` 自动生成（勿手改），调色板取自 MuseLoop 亮色设计令牌 |
| `museloop-logo.svg` | MuseLoop 应用图标，用作 favicon |

## 用法

```bash
bash branding/apply.sh
```

## 跟上游

CAO 升级会整体替换 `web_ui` 目录，重跑 `apply.sh` 即可恢复；
颜色层按新版本的选择器重新生成，不会与上游冲突。原始 `index.html` 备份为 `index.html.orig`。
