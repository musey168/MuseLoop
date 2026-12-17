# vendor/cao-2.5.5

CAO **v2.5.5**（上游 tag `v2.5.5`，commit `d094b4b`）的完整源码，已做**源码级中文化**。

| 项 | 说明 |
| --- | --- |
| 来源 | https://github.com/awslabs/cli-agent-orchestrator/tree/v2.5.5 |
| 中文化方式 | `branding/sinicize-source.py` + `branding/i18n-dict.json`（与运行时覆盖层同一份字典） |
| 改动范围 | 前端 `web/src` 的 JSX 文本与白名单属性（337 + 192 处）、9 处显式补丁（模板前缀、跨节点文案、后端异常消息与对应判断、`index.html` 的 lang）；**产品名称、标题与图标保持上游原样** |
| 未改动 | 逻辑、样式、测试、依赖、构建配置 |

## 重新中文化（跟上游）

```bash
# 1. 拉取新的上游源码到任意目录
# 2. 重跑脚本（字典不变）
python3 branding/sinicize-source.py /path/to/cao-src
```

## 与运行时覆盖层的关系

- 已安装的 CAO（`uv tool install`）用的是**运行时覆盖层**：`branding/apply.sh`
  注入 `museloop-light.css` + `museloop-i18n.js`，不改源码。
- 本目录是**源码级**中文化版本，用于自行构建 / 二次开发。
- 两者用同一份字典（`i18n-dict.json`），文案保持一致。
