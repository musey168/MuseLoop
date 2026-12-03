# 给 MuseLoop 接 PR 自动审查：pr-agent 与替代方案调研

调研时间：2026-12-03。目标：给公开仓库 `musey168/MuseLoop`（以及私有仓库 Musey）接一个"PR 自动审查/自动交付" bot，要求审查结论进 PR 评论、不占本机资源、模型尽量用 MiniMax 这类国内 OpenAI 兼容服务。

标注约定：**【官方】** = 项目或厂商自己的文档/仓库；**【社区】** = 第三方博客、对比文章、行情站；**【推断】** = 我基于官方信息做的推导，尚未实测。

---

## 一、结论速览

1. **pr-agent 可以完全跑在 GitHub 托管 runner 上**，不占本机任何资源；公开仓库的标准 runner 免费，所以"不占本机 + 零成本"在 `musey168/MuseLoop` 上成立。【官方】
2. **它原生支持 OpenAI 兼容端点**：`config.model = "openai/<模型名>"` + `OPENAI.API_BASE` / `OPENAI.KEY`（或 `OPENAI__API_BASE` / `OPENAI__KEY`），因此 MiniMax、DeepSeek 这类国内服务可以直接接，不用改代码。【官方】
3. **"只在需要时审查"要做两件事**：把 `github_action_config.auto_review/auto_describe/auto_improve` 显式设为 `false`（不设默认会自己跑），再留 `issue_comment` 触发，用 `/review` 评论按需触发；或者用 `pull_request: types: [labeled]` + 标签 `ai-review` 触发（action 源码按 `pr_actions` 列表匹配 event action，`labeled` 可用）。【官方】
4. **私有仓库要花 Actions 额度**：Free 计划每月约 2,000 个 Linux 分钟，超出按 $0.006/分钟计费；Musey 若只在少数 PR 上按需审查，一个 PR 一次审查通常 2–5 分钟，一个月十几个 PR 也就几十到一百分钟，成本可忽略。【官方 + 推断】
5. **MuseLoop 自己已经有一套 PR 审查/交付流水线**（`skills/museloop/SKILL.md` 的"交付流水线"、`plugins/delivery/`），跑在接单电脑上、用 `deliver` / `deliver-review` 标签驱动。加 GitHub Actions 上的 pr-agent 是**第二条并行审查路径**，两者结论格式与"挡上线"判定规则不同，需要先决定谁说了算。【仓库内文档】
6. 如果不想要第三方 action 的黑盒，可以**自己写 60 行 GitHub Action**（Node 内置 fetch + `GITHUB_TOKEN` 发 PR 评论），依赖只有 MiniMax 的 OpenAI 兼容接口，行为完全可控。【推断】

---

## 二、pr-agent 是什么、跑在哪

| 部署形态 | 说明 | 要不要常驻进程 | 出处 |
| --- | --- | --- | --- |
| GitHub Action（官方推荐） | 仓库根放 `.github/workflows/pr_agent.yml`，`uses: the-pr-agent/pr-agent@main`，Docker 镜像在 runner 上跑 | 不要 | 【官方】[README](https://github.com/The-PR-Agent/pr-agent/blob/main/README.md)、[GitHub 集成文档](https://docs.pr-agent.ai/installation/github/) |
| CLI | 本地/自建脚本里跑 `pr-agent --pr-url=...` | 不要（一次性） | 【官方】[README](https://github.com/The-PR-Agent/pr-agent/blob/main/README.md) |
| Docker / 自建 webhook 服务 | 起一个常驻服务收 GitHub webhook | **要**，占本机 | 【官方】[README](https://github.com/The-PR-Agent/pr-agent/blob/main/README.md) |
| GitHub App（官方托管/自建） | Qodo 提供的 SaaS 或自建 App | SaaS 不要；自建要 | 【官方】[automations_and_usage.md](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/automations_and_usage.md) |

- 仓库活跃度：MIT 许可，约 16.8k star，最近推送 2026-12-02，open issues 78。【官方】[GitHub API](https://api.github.com/repos/The-PR-Agent/pr-agent)
- 官方 action 定义在仓库根 `action.yaml`（`runs.using: docker`），所以 `uses: the-pr-agent/pr-agent@main` 是正确写法；action 文档自己也建议把 action 固定到 commit SHA、把镜像固定到 digest。【官方】[action.yaml](https://github.com/The-PR-Agent/pr-agent/blob/main/action.yaml)、[SECURITY.md 提示](https://github.com/The-PR-Agent/pr-agent/blob/main/action.yaml)
- 项目身份变更：仓库已由 Qodo 捐给社区维护，Qodo 自己的商业版叫 Qodo Merge，对开源项目免费；两者不是同一个东西。【官方】[README](https://github.com/The-PR-Agent/pr-agent/blob/main/README.md)、[Qodo 开源版](https://www.qodo.ai/solutions/open-source/)

**结论**：我们要的"不占本机资源"对应的是 GitHub Action 形态；自建 webhook 服务反而是占本机的那条路。

---

## 三、成本：本机 0 元，私有仓库消耗 Actions 额度

- **公开仓库用标准托管 runner 免费**，无分钟上限；GitHub Pages 与 Dependabot 同样免费。【官方】[GitHub Actions 计费](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- **私有仓库**从账号的 included compute 里扣，超出后按标准费率计费。【官方】[同上](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- 官方口径：included compute 是金额不是分钟数，**$300 ≈ 50,000 分钟标准 Linux runner（$0.006/分钟）**；Free 计划每月 $12，Pro/Team 每月 $18（社区换算即 2,000 / 3,000 分钟）。【官方 + 社区】[计费页](https://docs.github.com/en/billing/concepts/product-billing/github-actions)、[分钟单价](https://docs.github.com/en/billing/reference/actions-minute-multipliers)、[社区换算](https://www.starsling.dev/github-actions-pricing)
- 标准 runner 单价：Linux 2 核 $0.006/分钟、Linux 1 核 $0.002、Windows $0.010、macOS $0.062；大 runner 在公开仓库也要收费。【官方】[分钟倍率与单价](https://docs.github.com/en/billing/reference/actions-minute-multipliers)
- Copilot code review 在私有仓库也会占 included compute，公开仓库免费。【官方】[计费页](https://docs.github.com/en/billing/concepts/product-billing/github-actions)

**推断**：Musey 私有仓库按需审查（一个 PR 一次 review，含拉镜像约 2–5 分钟），一个月 20 次也就 40–100 分钟，远低于 2,000 分钟免费额度；真正会烧额度的是每次 push 都自动重审和自建大 runner。

---

## 四、怎么配：Secret、模型、触发、评论方式

### 4.1 必需的 Secret

| Secret | 说明 | 出处 |
| --- | --- | --- |
| `OPENAI.KEY`（或 `OPENAI__KEY`） | 走 OpenAI 兼容通道时就是 MiniMax / DeepSeek 的 key | 【官方】[changing_a_model](https://docs.pr-agent.ai/usage-guide/changing_a_model/) |
| `OPENAI.API_BASE`（或 `OPENAI__API_BASE`） | OpenAI 兼容端点地址 | 【官方】同上 |
| `GITHUB_TOKEN` | GitHub 自动生成，但必须显式通过 `env` 传给 action，否则报 `GITHUB_TOKEN not set` | 【官方】[GitHub 集成文档](https://docs.pr-agent.ai/installation/github/) |

其他可选：`GITHUB_TOKEN` 权限需 `contents: read` + `issues: write` + `pull-requests: write`；启用 `github.publish_as_check_run` 或 `pr_reviewer.publish_merge_recommendation_status` 再加 `checks: write`。【官方】[GitHub 集成文档 · 权限](https://docs.pr-agent.ai/installation/github/)

### 4.2 用 MiniMax 当模型

MiniMax 官方同时提供 OpenAI 兼容与 Anthropic 兼容两套端点：

- 国内 OpenAI 兼容：`https://api.minimax.cn/v1`；Anthropic 兼容：`https://api.minimax.cn/anthropic`；模型 `MiniMax-M3.1-Flash`。【官方】[MiniMax 其他工具接入（国内）](https://platform.minimaxi.com/docs/m-plan/other-tools.md)
- 国际 OpenAI 兼容：`https://api.minimax.io/v1`。【官方】[MiniMax OpenAI SDK 文档](https://platform.minimax.io/docs/api-reference/text-openai-api.md)
- **注意**：官方这几页说的是 **Token Plan（订阅）Key**；社区资料提示 `chat.minimax.io` 的订阅 Key 不能用于编程工具，要用开放平台"API Keys"里的按量 Key。【官方 + 社区】[同上](https://platform.minimaxi.com/docs/m-plan/other-tools.md)、[社区说明](https://github.com/gameworkerkim/vibe-investing/blob/main/TechDoc/MiniMax%20Coding%20Guide/minimax-coding-guide.en.md)

pr-agent 侧写法（官方原话要点）：OpenAI 兼容端点用 `openai/` 前缀，端点和 key 配在 `[openai]` 段下，也可以用 `OPENAI__API_BASE` / `OPENAI__KEY` 环境变量；模型不在 PR-Agent 的 token 表里时要设 `config.custom_model_max_tokens`。【官方】[changing_a_model](https://docs.pr-agent.ai/usage-guide/changing_a_model/)

```yaml
env:
  config.model: "openai/MiniMax-M3.1-Flash"
  config.fallback_models: "[]"
  config.custom_model_max_tokens: "204800"
  OPENAI.API_BASE: ${{ secrets.OPENAI_API_BASE }}   # https://api.minimax.cn/v1
  OPENAI.KEY: ${{ secrets.OPENAI_KEY }}             # MiniMax 的 key
```

**【推断】** 官方例子把 key 放在 `.secrets.toml` 的 `[openai]` 段；用 workflow `env` 时对应的是 `OPENAI.KEY` / `OPENAI.API_BASE`（单下划线）或 `OPENAI__KEY` / `OPENAI__API_BASE`（双下划线），两种写法二选一，**第一次接的时候两种都试一遍**，以实际跑通为准。

DeepSeek 同理：官方 base `https://api.deepseek.com`，模型 `deepseek-flash`、`deepseek-v4-pro`。【官方】[DeepSeek API 文档](https://api-docs.deepseek.com/)

### 4.3 配置文件

- 仓库根放 `.pr_agent.toml`，按段写 `[config]` / `[pr_reviewer]` / `[pr_code_suggestions]` 等；workflow 里就只需要 `GITHUB_TOKEN` 和模型 key。【官方】[GitHub 集成文档 · Using Configuration Files](https://docs.pr-agent.ai/installation/github/)
- 完整配置项清单（含默认值）见官方 configuration reference。【官方】[configuration_reference.md](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/configuration_reference.md)、[configuration.toml 模板](https://github.com/The-PR-Agent/pr-agent/blob/main/pr_agent/settings/configuration.toml)

### 4.4 触发方式

| 触发 | 怎么写 | 出处 |
| --- | --- | --- |
| 评论触发 | workflow 里加 `on: issue_comment:`，PR 里发 `/review`（还有 `/describe`、`/improve`、`/ask "..."`、`/update_changelog`） | 【官方】[automations_and_usage.md](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/automations_and_usage.md) |
| 自动审查（PR 打开即跑） | `github_action_config.auto_review: "true"`；**不设这三个变量时默认会跑 describe + review** | 【官方】同上 + action 源码 [github_action_runner.py](https://github.com/The-PR-Agent/pr-agent/blob/main/pr_agent/servers/github_action_runner.py) |
| 只在某些 PR 事件上跑 | `github_action_config.pr_actions`，默认 `["opened","reopened","ready_for_review","review_requested"]`；`synchronize`（push 后重审）需显式加入 | 【官方】同上 |
| 标签触发 | workflow `on: pull_request: types: [labeled]` + `if: github.event.label.name == 'ai-review'` + `pr_actions` 含 `"labeled"`；源码是按 event action 是否在 `pr_actions` 里判断，所以 `labeled` 可用 | 【官方】[github_action_runner.py](https://github.com/The-PR-Agent/pr-agent/blob/main/pr_agent/servers/github_action_runner.py) |
| 人工 review 后再跑 | `on: pull_request_review: types: [submitted]` + `github_action_config.review_commands: '["/review"]'`（默认只认 `changes_requested` 且作者是 User） | 【官方】[automations_and_usage.md](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/automations_and_usage.md) |

### 4.5 结论发到哪里

- 默认作为 PR 评论发布（`github.publish_output` 默认 true）。【官方】[configuration_reference.md](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/configuration_reference.md)
- 每条发现会作为 inline 评论贴到对应代码行（`pr_reviewer.inline_key_issues` 默认 true），GitHub 上有；GitLab/Gitea 等按各平台能力。【官方】同上
- 想不出现在 PR 里而进 Checks：`github.publish_as_check_run: true`（需 `checks: write`）。【官方】同上 + [GitHub 集成文档](https://docs.pr-agent.ai/installation/github/)
- 代码建议可做成可直接 commit 的 suggestion：`pr_code_suggestions.committable_code_suggestions`（默认 false）。【官方】同上
- PR-Agent 不会默认批准 PR；自动批准是主机侧可选开关 `config.enable_auto_approval`，默认关。【官方】[FAQ](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/faq/index.md)

---

## 五、已知坑

1. **fork 的 PR 拿不到 secret**：`pull_request` 事件下 fork PR 没有仓库 secret，`${{ secrets.XXX }}` 会静默展开成空字符串而不是报错。要支持外部贡献者，官方方案是换成 `pull_request_target`——但那会让 workflow 带着仓库 secret 在基仓库上下文里跑，属于高危姿势。【官方】[GitHub 集成文档 · fork 支持](https://docs.pr-agent.ai/installation/github/)、[GitHub pull_request_target 安全指南](https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target)
2. **Dependabot 的 PR 同理**，secret 在 Dependabot secrets 下；官方例子里的 `github.event.sender.type != 'Bot'` 条件会直接跳过这类运行。【官方】[GitHub 集成文档 · Troubleshooting](https://docs.pr-agent.ai/installation/github/)
3. **权限不足会报 "Permission denied"**：需要 `contents: read` / `issues: write` / `pull-requests: write`。【官方】同上
4. **重复评论/重复审查**：默认配置下 PR 一开就自动 describe + review，每次 push 还能再触发（需 `synchronize` 打开）。`config.skip_unchanged_diff = true` 可以在 diff 没变时跳过（rebase、改基分支都不再重复刷）；PR-Agent 会在同一条评论里记录"本次跳过及原因"。【官方】[automations_and_usage.md](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/automations_and_usage.md)
5. **429 / 限流**：同一模型默认重试 4 次（`config.num_retries`，上限 10），每次等待 `Retry-After` 或指数退避；再失败才走 `config.fallback_models`。**`config.ai_timeout` 治不了纯 429**。想看到失败原因，workflow env 里设 `pr_reviewer.publish_error_details: "true"`（这个不能用 `.pr_agent.toml` 配）。【官方】[changing_a_model](https://docs.pr-agent.ai/usage-guide/changing_a_model/)、[GitHub 集成文档 · Rate Limiting](https://docs.pr-agent.ai/installation/github/)
6. **YAML 写法坑**：数组型配置必须是字符串，`config.fallback_models: '["m1"]'`，写成 YAML 列表会解析成 "Invalid JSON format"。【官方】[GitHub 集成文档 · Troubleshooting](https://docs.pr-agent.ai/installation/github/)
7. **PR 改动文件超过 3000 个**会被 GitHub 拦下，报 "PR-Agent command was not run"。【官方】同上
8. **公开仓库的 Actions 日志是公开的**，任何能读仓库的人都能看；key 只能放 Secrets，绝不能写进 workflow 或 `echo` 出来。【推断，基于 GitHub 日志可见性】
9. **只设 key 不设 `config.model` 不会切 provider**，仍会用默认 OpenAI 模型并只认 OpenAI key。【官方】[GitHub 集成文档](https://docs.pr-agent.ai/installation/github/)

---

## 六、替代方案对比

| 方案 | 跑在哪 | 活跃度 | 要自己的模型 key 吗 | 能否用 MiniMax/DeepSeek | 配置复杂度 | 长期凭据 |
| --- | --- | --- | --- | --- | --- | --- |
| **pr-agent**（GitHub Action） | GitHub 托管 runner | 高：16.8k star，2026-12-02 仍有推送，MIT | 要 | **可以**，LiteLLM 的 `openai/` 前缀 + 自定义 base | 中：workflow + `.pr_agent.toml` | 仓库 secret（MiniMax key） |
| **CodeRabbit** | CodeRabbit 托管服务（GitHub App） | 高（商业产品） | 不要，用它自己的模型 | 不行（代码出境到它的服务） | 低：装 App + `.coderabbit.yaml` | 它的账号 |
| **Claude Code Action**（anthropics/claude-code-action） | GitHub 托管 runner | 高：10.2k star，2026-12-03 有推送，MIT | 要（Anthropic / Bedrock / Vertex / Foundry） | **推断可行**：官方只列上述四家，但 CLI 层认 `ANTHROPIC_BASE_URL`，MiniMax 有 Anthropic 兼容端点 | 中高：要装 GitHub App、权限多 | 仓库 secret |
| **gemini-cli-action** | GitHub 托管 runner | **低**：246 star，最后推送 2025-08-06 | 要（Google AI Studio） | 推断可行（`GEMINI_API_KEY` + 自定义 base） | 中 | 仓库 secret |
| **自己写一个小 Action** | GitHub 托管 runner | 自己维护 | 要 | 可以（原生 fetch 打 OpenAI 兼容接口） | 低到中：约 60 行 Node，无第三方依赖 | 仓库 secret |
| **MuseLoop 自带 delivery 流水线** | 自己的接单电脑 | 仓库内已有 | 用本机配好的 Codex/Gemini | 本机已有即可 | 已有文档 | 本机 |

出处与说明：

- pr-agent 活跃度数据来自 GitHub API【官方】[api.github.com/repos/The-PR-Agent/pr-agent](https://api.github.com/repos/The-PR-Agent/pr-agent)
- Claude Code Action 活跃度同源【官方】[api.github.com/repos/anthropics/claude-code-action](https://api.github.com/repos/anthropics/claude-code-action)；功能与云厂商支持见其 README【官方】[README](https://github.com/anthropics/claude-code-action)
- gemini-cli-action 活跃度同源【官方】[api.github.com/repos/google-gemini/gemini-cli-action](https://api.github.com/repos/google-gemini/gemini-cli-action)
- CodeRabbit 公开仓库免费、私有仓库要付费、限流口径来自其文档与社区汇总【官方 + 社区】[docs.coderabbit.ai](https://docs.coderabbit.ai/)、[定价社区汇总](https://repowise.dev/blog/comparisons/coderabbit-pricing)
- MiniMax 有 Anthropic 兼容端点，因此 claude-code-action 那条路技术上可行，但官方文档未列，属于【推断】，需实测。

---

## 七、给 MuseLoop 的具体建议

1. **公开仓库先上 pr-agent 的"按需审查"模式**：默认不自动跑，只有打了 `ai-review` 标签或评论 `/review` 才审，结论作为 PR 评论 + inline 出现。公开仓库 runner 免费，本机零占用。
2. **不要开 `synchronize`**：推新提交不自动重审，避免同一 PR 反复刷屏；确需重审时再评论 `/review`。
3. **模型用 MiniMax 国内端点**：`config.model: "openai/MiniMax-M3.1-Flash"`，`OPENAI.API_BASE=https://api.minimax.cn/v1`，`OPENAI.KEY` 存仓库 secret；设 `config.custom_model_max_tokens`；`config.fallback_models` 可留一个 DeepSeek 兜底。**先用一条测试 PR 验证两种 env 写法哪一种跑通。**
4. **私有仓库 Musey 也加，但只在需要时**：按标签/评论触发，Free 计划 2,000 分钟额度绰绰有余；不需要为它单独买 runner。
5. **先决定和 MuseLoop 自己的交付流水线谁说了算**：仓库已有 `deliver` / `deliver-review` 标签驱动的审查（跑在接单电脑上、有"挡上线"判定）。若两边同时审，会出现两份结论、两套口径。建议要么只用一边，要么明确写成"GitHub 侧是补充意见，不参与合并判定"。
6. **安全基线**：Secret 只放仓库 Secrets；workflow 固定到 action 的 commit SHA；给 `dev`/`stable` 分支加保护，禁止 PR 修改 `.github/workflows/**`；不接 fork PR（用 `pull_request` 而不是 `pull_request_target`），避免把 key 暴露给外部代码；模型输出会公开贴在 PR 上，别让 bot 回显任何密钥。

---

## 八、来源清单

**官方（项目/厂商自有）**

- pr-agent 仓库与 README：https://github.com/The-PR-Agent/pr-agent
- GitHub Action 安装与故障排查：https://docs.pr-agent.ai/installation/github/
- 换模型 / OpenAI 兼容端点 / 重试兜底：https://docs.pr-agent.ai/usage-guide/changing_a_model/
- 自动触发与命令：https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/automations_and_usage.md
- 配置项全表：https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/configuration_reference.md
- FAQ（含不自动批准、数据流向）：https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/faq/index.md
- action 定义与镜像固定建议：https://github.com/The-PR-Agent/pr-agent/blob/main/action.yaml
- action 运行逻辑（event action 与 pr_actions 匹配）：https://github.com/The-PR-Agent/pr-agent/blob/main/pr_agent/servers/github_action_runner.py
- GitHub Actions 计费（公开仓库免费）：https://docs.github.com/en/billing/concepts/product-billing/github-actions
- Actions 单价与倍率：https://docs.github.com/en/billing/reference/actions-minute-multipliers
- pull_request_target 安全：https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target
- Actions 安全加固：https://docs.github.com/en/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions
- MiniMax 国内端点与模型：https://platform.minimaxi.com/docs/m-plan/other-tools.md
- MiniMax 国际端点（OpenAI SDK）：https://platform.minimax.io/docs/api-reference/text-openai-api.md
- DeepSeek API：https://api-docs.deepseek.com/
- Claude Code Action：https://github.com/anthropics/claude-code-action
- gemini-cli-action：https://github.com/google-gemini/gemini-cli-action
- CodeRabbit 文档：https://docs.coderabbit.ai/

**社区**

- Actions 分钟换算（2,000 / 3,000 / 50,000）：https://www.starsling.dev/github-actions-pricing
- CodeRabbit 定价与限流汇总：https://repowise.dev/blog/comparisons/coderabbit-pricing
- PR-Agent 与同类方案对比：https://www.robinreview.dev/blog/coderabbit-alternatives-free-open-source
- MiniMax Key 类型注意事项：https://github.com/gameworkerkim/vibe-investing/blob/main/TechDoc/MiniMax%20Coding%20Guide/minimax-coding-guide.en.md

**本仓库**

- 已有交付/审查流水线：skills/museloop/SKILL.md、plugins/delivery/

**未核实 / 待验证**

- pr-agent 里 MiniMax 的 `OPENAI.KEY` vs `OPENAI__KEY` 两种写法哪一种被正确下发给 LiteLLM，需实跑一次确认。
- MiniMax 的 Token Plan Key 在服务端是否限制并发/地域，需实跑确认。
- MuseLoop 私有仓库的实际 Actions 计划与 included compute 余额，需查账号设置。

测试：这个 PR 只用来验证 pr-agent 能不能在云端自动审查。
