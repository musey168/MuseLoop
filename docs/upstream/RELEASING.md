# 发布 museloop

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

本项目通过 GitHub Actions 发布到 [PyPI](https://pypi.org/project/museloop/)。这条流水线的
设计是：每次发布都**先走 TestPyPI**，做一次冒烟测试，然后停下来等维护者批准正式发布。

一次发布的起点有两种：**每周一 09:17 UTC 自动触发**（前提是上次发布之后有东西合入），
或者**手动触发**。无论哪种，最终都停在一个打了标签的 GitHub Release 上。发布到 PyPI
通常需要**两位维护者**：一位从 tag 启动 **Publish to PyPI**，另一位批准 PyPI 上传——
不过 `pypi` 环境的 `can_admins_bypass` 设置允许仓库管理员批准自己的运行并独自完成发布。

## 流水线概览

```
release.yml (weekly schedule, or manual)
  ├─► preflight      (scripts/release_preflight.py: on main, ci.yml green at the exact
  │                   commit, previous release complete, bump derived from the commits;
  │                   a scheduled run REFUSES a major and hands it to a person)
  └─► release        (bump pyproject.toml + uv.lock + devcontainer feature + changelog,
                      run the same version check publish runs, then commit + tag + ONE
                      atomic push, then a GitHub Release; the run summary says how to
                      publish it)

publish-to-pypi.yml (a maintainer dispatches `release` from the tag, or publishes a Release)
              ├─► verify-release-version (seconds: tag == pyproject.toml == uv.lock ==
              │                           devcontainer feature, and the version is on
              │                           neither TestPyPI nor PyPI; fails BEFORE the builds)
              ├─► build-wheels / build-sdist (per-platform wheels + one sdist, Web UI bundled)
              ├─► publish-testpypi (environment: testpypi, OIDC)
              ├─► smoke-test       (install from TestPyPI, verify entry points, run `museloop tui`)
              └─► publish-pypi     (environment: pypi — MAINTAINER APPROVAL GATE)
```

之所以有 `verify-release-version`，是因为 v2.5.1、v2.5.2 和 v2.5.4 各自被打在一个
尚未 bump 版本的提交上，它们构建出了已经发布过的文件名、跑了大约 80 分钟，然后才在
TestPyPI 上以 `400 File already exists` 失败。它运行
`scripts/assert_release_version.py`，该脚本的失败信息会针对它发现的具体情形给出补救
办法。在发布链路上它还会运行 `make check-agui-trace-release`，缺失或过期的 museloop
Dojo trace 会被拒绝。**Release** 在打标签之前会跑这两项检查，因此它们会拒绝的代码树
永远不会变成标签和 GitHub Release。

认证使用 [PyPI Trusted Publishing（OIDC）](https://docs.pypi.org/trusted-publishers/)——
GitHub 里不存放任何 API token 密钥。

---

## 一次性设置（每个项目，由维护者执行）

### 1. 配置 Trusted Publishers

**PyPI：**
1. 打开 https://pypi.org/manage/account/publishing/
2. 「Add a new pending publisher」，填写：
   - PyPI 项目名：`museloop`
   - Owner：`musey168`
   - Repository：`museloop`
   - Workflow：`publish-to-pypi.yml`
   - Environment：`pypi`

**TestPyPI：**
1. 打开 https://test.pypi.org/manage/account/publishing/
2. 同样的值，但 Environment 填 `testpypi`

### 2. 配置 GitHub Environments

在 GitHub 中：**Settings → Environments**。

**`testpypi`**——不做任何限制。（冒烟测试在这里跑，不需要审批。）

**`pypi`**——这是审批闸门：
- **Required reviewers：** 添加能够批准正式发布的维护者团队 / 用户名。
- **Deployment branches and tags：** 限制为匹配 `v*` 的标签，这样只有打了标签的发布才能晋升到正式环境。

  > **线上实际设置与此不同（2026-11-02 记录）：** `pypi` 策略除 `v*` 标签外也接受
  > `main` 分支。`release` 链路并不依赖这一点：它的 `verify-release-version` 步骤会
  > 拒绝任何不是标签的 ref。下面的 `pypi` 应急通道可以从 `main` 运行，那里只检查代码
  > 树与 PyPI。

### 3. 确认 Web UI 构建在 CI 中可用

无需配置——`build` 任务会在 `web/` 下执行 `npm ci && npm run build`，并在 `uv build`
之前把 `web/dist/` 复制到 `src/museloop/web_ui/`。
按照 `pyproject.toml` 中的 `[tool.hatch.build].artifacts`，wheel 产物会包含这些内容。

---

## 每周发布

**它为什么存在：** 过去发布要靠有人记得去切一刀，有些修复——其中一些与安全相关——
在 `main` 上躺了好几周都没发（#651）。

**它做什么，每周一 09:17 UTC**（全年按 UTC，cron 不跟随夏令时）：

1. 找到上一次发布：`main` 上最新的 `vX.Y.Z` 标签。像 `v2.6.0rc1` 这样的标签会被忽略。
2. 如果自那之后没有合入任何东西，就停止。这次运行是绿的，什么也不会发布。机器人自己
   那条 `chore(agent-plugin): repin packages to vX.Y.Z` 提交（发布流程每次发布后会推它）
   不算作「有东西合入」。
3. 从提交信息推导版本号 bump
   （[Conventional Commits](https://www.conventionalcommits.org/)）：

   | 自上次发布以来的提交包含 | Bump |
   |---|---|
   | 带 `!` 的主题行（`feat!: …`、`build(deps)!: …`）或 `BREAKING CHANGE:` 脚注 | **major**：会被拒绝，见下文 |
   | `feat:` 或 `feat(scope):` 主题行 | minor |
   | 其他任何内容 | patch |

   只有**主题行**和**脚注**算数，因为规范把这两个标记放在那里。描述中间引用的
   `BREAKING CHANGE:`、代码块里的、或 `>` 之后的，都不会让这次发布变成 major。
4. 发布：bump 版本、打标签、创建 GitHub Release，然后**停下**。运行摘要会说明如何发布
   它：维护者从新 tag 触发 **Publish to PyPI**，并带上 `environment: release`
   （先 TestPyPI，再冒烟测试，然后上传 PyPI），并且由**另一位**维护者批准上传。
   `pypi` 环境不会允许触发它的那位批准自己的运行。

   在那次发布出现在 PyPI 上之前，下周一会被拒绝（"not verifiably on PyPI"），所以未发布的
   版本永远不会被跳过。

**它什么时候拒绝**（运行标红，什么也不 bump、不打标签、不发布）：

| 运行提示 | 原因 | 该怎么办 |
|---|---|---|
| `a scheduled run never cuts a major release` | 自上次发布以来有提交被标记为 breaking。绝不能在无人盯守时切出 major。 | 如果确实是 breaking，就手动运行 **Release** 并指定 `bump=major`。在那之前每次定时运行都会拒绝。 |
| `carry a breaking-change marker outside the subject and the footer` | 有一行正文看起来像 breaking 标记。在 squash 合并的情况下，它可能是被 squash 的某个提交带来的真实破坏，所以定时流程无法判断。 | 在运行摘要里读那一行。手动运行 **Release**：如果是 breaking 就用 `bump=major`，否则用摘要里显示的 bump。 |
| `ci.yml is '…' at <sha>` | CI 缺失、仍在运行，或在该确切提交处标红。 | 等 CI 跑完，或修好 `main`。下周一会再试。 |
| `the previous release vX.Y.Z is not a published GitHub Release` / `not verifiably on PyPI` | 上一次发布还没发布到 PyPI，或者中途停下了。定时流程绝不会越过它。 | 从那个 tag 触发带 `environment: release` 的 **Publish to PyPI**，并让另一位维护者批准；或者手动把它完成或作废重来。 |

## 手动切一次发布

1. 在 `main` 上通过 Actions → 「Run workflow」触发 **`Release`** 工作流：
   - 选择 `patch`、`minor` 或 `major`。若提交信息指向别的 bump、或上一次发布尚未完成，
     运行摘要会提醒你。
   - 它拒绝从 `main` 以外的任何分支运行，也拒绝在 `ci.yml` 运行不是全绿的提交上运行。
   - `release.yml` 会 bump `pyproject.toml`、`uv.lock` 与 devcontainer feature，运行与
     `verify-release-version` 相同的版本检查，然后提交、打上 `v<version>` 标签、用一次
     原子推送把两者一起推上去，并创建 GitHub Release。
   - 变更日志不是从提交主题行生成的。bump 会把单独的 `## [Unreleased]` 小节提升为
     `## [X.Y.Z] - YYYY-MM-DD`，在其上方插入一个新的空 `## [Unreleased]`，并把校验
     过的 `changelog.d/<PR>.<type>.md` 片段合并进被提升的小节。发布提交包含这些被收集
     片段的删除。小节标题缺失或重复会拒绝发布。空的 Unreleased 小节是允许的，因为发布
     策略是从提交推导要不要发布，变更日志条目不是预检的要求。
   - 如果 `uv lock` 会改动 `uv.lock` 中超出本项目自身版本行的任何内容，bump 会拒绝：
     发布提交是不经 PR 直接进 `main` 的，因此它只能带上版本 bump 这一件事。请先在一个
     经过评审的 PR 里对 `main` 重新 lock。
2. 工作流创建的 GitHub Release **不会**启动 **`Publish to PyPI`**：用工作流自己的 token
   做的发布不会触发任何工作流。请自己启动它：Actions → **Publish to PyPI** → 「Run
   workflow」，**使用来自该 tag 的工作流** `v<version>`，`environment: release`。这样你
   就是那次运行的 actor，因此 PyPI 步骤需要另一位维护者批准。它会运行：
   - `verify-release-version` 会在数秒内拒绝这样的 tag：其版本在 `pyproject.toml`、
     `uv.lock` 与 devcontainer feature 上没有保持一致，或者 TestPyPI / PyPI 已经在提供
     该版本。
   - `build-wheels` 与 `build-sdist` 运行（各平台 wheel + 打包了 Web UI 的 sdist）。
   - `publish-testpypi` 发布到 TestPyPI。
   - `smoke-test` 从 TestPyPI 安装并运行 `museloop --help`、`museloop-server --help`、
     `museloop-mcp-server --help`。
   - `publish-pypi` **暂停**，等待维护者在 `pypi` 环境中批准。一位必需审批者在 Actions
     运行上点击 **Review deployments → Approve**，才会发布到正式环境。

### 从 tag 出发的完整发布链（`environment: release`）

它运行的正是已发布 GitHub Release 会运行的东西：`verify-release-version`（标签、代码树
与两个索引）、构建、`publish-testpypi`、`smoke-test`，然后是隔着维护者审批闸门的
`publish-pypi`。这就是每周发布与手动切出的发布抵达 PyPI 的方式：一位维护者从
`release.yml` 推送出的 `v*` tag 触发它，另一位维护者批准。从分支而不是 `v*` tag 触发
时，它会在 `verify-release-version` 处失败。

### 仅手动发布到 TestPyPI（不发布正式版）

有时你只是想快速验证一次构建，而不想真的切一次发布：

1. Actions → **Publish to PyPI** → 「Run workflow（运行工作流）」
2. 选择 `environment: testpypi`
3. `verify-release-version` 会检查 `pyproject.toml`、`uv.lock` 与 devcontainer feature
   三者一致，并确认该版本**尚未出现在 TestPyPI 上**（这条路径只问 TestPyPI，PyPI 的状态
   与它无关）。TestPyPI 从不接受同一个文件名两次，所以做快速验证的构建需要一个此前
   没在那里上传过的版本。如果从 `v*` tag 触发，标签也会与代码树做比对。
4. 随后运行 `build-wheels` + `build-sdist` + `publish-testpypi`。冒烟测试与正式发布步骤
   会被跳过。

### 手动发布到 PyPI（应急通道）

如果一次发布已经切出，但自动流水线中途失败，你需要重试正式发布步骤：

1. Actions → **Publish to PyPI** → 「Run workflow（运行工作流）」
2. 选择 `environment: pypi`
3. 从 `v*` tag 触发它。此时 `verify-release-version` 会把标签与代码树做比对
   （`pypi` 环境的线上策略也接受 `main`，那里只检查代码树），并检查该版本尚未出现在
   PyPI 上。然后构建会运行，`publish-testpypi` + `smoke-test` 被跳过（它们已经跑过了），
   而 `publish-pypi` 会撞上维护者审批闸门。

---

## 故障排查

**首次发布时报 "pending publisher" 错误：**
预期之内。在第一次运行成功之前，PyPI 会把该发布者标记为 pending。之后就转为永久生效。

**冒烟测试失败并报 "No matching distribution"：**
TestPyPI 索引的同步最长可能需要一分钟。工作流会 sleep 30 秒；
如果还不够，就把它调大或重试。

**提示需要审批但找不到按钮：**
检查 `Settings → Environments → pypi → Required reviewers`。你必须列在其中。

**`verify-release-version` 失败（"tag vX.Y.Z names X.Y.Z but pyproject.toml says ..."）：**
标签被放在了一个尚未 bump 版本的提交上。在同一个 tag 上重跑工作流会以同样的方式失败，
因为它检出的是同一棵代码树。请合入一个同时 bump `pyproject.toml`、`uv.lock` 与
`.devcontainer/features/museloop/devcontainer-feature.json` 的 `chore: release vX.Y.Z` PR
（#899 的形态），然后删掉该标签及其 GitHub Release，并在那个合并提交上重新创建两者。

**Release 或 `verify-release-version` 失败（"trace missing or stale"）：**
已发布的 museloop Dojo AG-UI trace
（`examples/ag-ui/museloop-dojo/trace/museloop-dojo-trace.ndjson`）要么缺失，要么是按更早的
已提交结构文件录制的。PR 只会就此发出警告，因为重新录制需要一个已登录的 Claude Code。
**Release** 在打标签之前会跑同样的检查，因此通常情况下什么都没被打标签：由有 Claude Code
的人在 `main` 上运行 `make record-agui-trace`，合入结果，然后再次运行 **Release**。如果标签
与 GitHub Release 已经存在（比如手工创建的标签），就在那个合并提交上重新创建它们。该检查
只读取两个已提交的文件，不需要服务器或网络（`make check-agui-trace-release` 可在本地复现）。

没有 Claude Code 的维护者仍然可以通过 `pypi` 触发发布一个已经打好标签的版本
（参见「手动发布到 PyPI（应急通道）」）：trace 检查只在发布链路上运行，不在 `testpypi`
或 `pypi` 触发中运行。那样发布出去的版本带着过期的 trace，所以请在下一次发布前把它录好。

**`verify-release-version` 失败（"... is already on https://test.pypi.org"）：**
该版本在流水线后段失败之前的某次运行中已经到了 TestPyPI。两个索引都不接受同一个文件名
两次，所以这个版本已经作废：通过一个 `chore: release` PR bump 到下一个 patch 版本，并在
其上重新创建标签与 Release。

**发布预检拒绝 major，或拒绝 subject/footer 之外的标记：**
见「每周发布」下的表格。定时流程不会猜，请带着你想要的 bump 手动运行 **Release**。

**Release 在「Bump version and promote the changelog」这一步失败，报 "`uv lock` changed N
line(s) of uv.lock beyond the museloop version"：**
runner 上的 uv 会重写 lock 中超出版本行的更多内容，通常是因为该 lock 是另一个 uv 写的。
此时没有提交任何东西。请用 CI 所用的 uv 在一个经过评审的 PR 里对 `main` 重新 lock
（`uv lock`，然后检查 diff），再重新发布。
