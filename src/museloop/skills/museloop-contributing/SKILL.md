---
name: museloop-contributing
description: 向 museloop 代码库提交改动 —— 本地开发流程、CI 门禁地图、提 PR 前的检查清单。当用户说"开个 PR"、"CI 为什么挂了"、"推送前先把检查跑一遍"、"mypy/Code Quality 这一项红了"、"加个测试并确认覆盖率"、"升一个依赖"、"uv.lock 的 diff 太吵"、"CVE 卡住了依赖门禁"，或者要把某段代码改动提到某个分支/PR 时使用。涵盖基于 uv 的构建/测试/检查、锁文件与 CVE 下限规则、ci.yml 里各个 job 及其通过/失败语义，以及避免"本地绿、CI 红"的硬规则。不适用于编写 Agent 技能、构建 provider/插件/MCP App，或操作运行中的会话。
---

# 给 museloop 提交改动

怎么改 **museloop** 代码库并让它顺利通过 CI。推分支或开 PR 之前先读这份。
权威的人类文档是 [`DEVELOPMENT.md`](https://github.com/musey168/museloop/blob/main/DEVELOPMENT.md)、
[`CONTRIBUTING.md`](https://github.com/musey168/museloop/blob/main/CONTRIBUTING.md) 和
[`CODEBASE.md`](https://github.com/musey168/museloop/blob/main/CODEBASE.md) ——
这份技能是操作清单，对应 CI 真正在执行的东西。

## 黄金规则（先读这五条）

1. **Python 工具一律通过 `uv` 跑。** `uv sync --locked --all-extras --dev`、
   `uv run pytest …`、`uv run mypy src/`、`uv run museloop …`。没有裸用 `pip` 的流程，
   CI 构建的 venv 也由 `uv` 管。仓库脚本在自己的文档里写成
   `python scripts/<name>.py`（比如 `scripts/sync_skills.py`，它的提示信息和
   `test_skill_packaging_parity.py` 都引用这个写法）—— 按 `uv run python scripts/<name>.py`
   跑，两边都满足。
2. **每次推送后都要看真实的那次 CI 运行 —— 不要只凭本地测试就宣布"做完了"。**
   去查：`gh pr checks <number>` 看 PR 上的每个工作流，或
   `gh run list --branch <branch> --workflow CI` 只看 `ci.yml`，然后
   `gh run view <id>` / `gh run view <id> --log-failed`。
3. **某个必检项意外失败时，把你这次提交改动的所有东西都 diff 一遍 ——
   包括 CI/工作流/配置文件**（`.github/workflows/*.yml`、`pyproject.toml`、
   `mypy.ini`）—— 再下结论说原因是既有的或外部的。信号往往就在你自己的 diff 里
   （`git diff <base>..HEAD -- .github/`）。工作流里一行键挪了位置，就能把一个被容忍的
   警告变成硬失败，反之亦然。
4. **必检的 CI 门禁红着的时候，绝不要把任务标成完成。** 门禁红 = *没做完*；
   去查原因，别给自己找理由。
5. **跟着仓库走，别改造仓库。** 别把无关的修复（比如全仓的类型错误）塞进一个功能 PR，
   也别顺手收紧某条 CI 策略当作无关改动的副作用。

## 本地开发流程

```bash
uv sync --locked --all-extras --dev # install (mirrors what CI does)
uv run pytest test/path/to/test_x.py   # run targeted tests while iterating
uv run black src/ test/             # format (CI checks --check)
uv run isort src/ test/             # import order (CI checks --check-only)
uv run ruff check --config pyproject.toml --no-respect-gitignore src/ test/ examples/ .github/pr-review/   # dead code -- BLOCKING, and green on main
uv run python scripts/mypy_ratchet.py  # type check -- the gate CI runs (see note below)
uv run mypy src/                    # the raw mypy output, if you want to read it
```

写测试**先红后绿**：先加一个能复现 bug/行为的失败测试，再实现到它通过。新功能和修 bug 都要带测试。

改动行保持 100% 的补丁覆盖率是**团队约定，不是门禁**。没有东西会因为它让你的构建失败：
仓库里没有 `codecov.yml`，也就没有配好的状态检查或目标值，而且 Unit Tests job 上传覆盖率时用的是
`fail_ci_if_error: false` —— 连上传坏掉都被容忍。把 Codecov 的评论当成一个需要交代理由的
评审信号，而不是一个要去追的红灯。

## CI 门禁地图（`.github/workflows/ci.yml`）

知道哪些 job 是**阻断**的、哪些是**容忍**的，才能分清真失败和噪音。
`test/test_museloop_contributing_skill_accuracy.py` 会在这张表和 `ci.yml` 对不上时失败，
所以信它 —— 改了 job 名就回来改这张表。

| 任务 | 运行内容 | 是否阻断 |
|-----|------|-----------|
| **Unit Tests** (3.11 / 3.12) | `uv run pytest test/ examples/workflow/tests/ examples/skills/tests/ examples/remote/ec2/tests/ --ignore=test/providers/test_kiro_cli_integration.py --ignore=test/e2e -m "not e2e" --cov=src/museloop --cov-branch --cov-fail-under=80 --cov-report=term-missing --cov-report=json -n auto --dist loadgroup` | **Yes** |
| ↳ 步骤: **校验 Markdown 链接** | `uv run python scripts/validate_markdown_links.py` —— 检查每个受版本控制的 `.md` 里的每个相对链接，包括 `skills/` | **Yes** |
| ↳ 步骤: **检查每个已构建的 Agent 插件包内部的链接** | `make check-agent-plugin-links` —— 单独构建每个 `agent-plugin/` 包并检查其链接，包括生成的 `README.md` 和 `CHANGELOG.md` | **Yes** |
| **Code Quality** | black `--check`、isort `--check-only`、`uv run ruff check --config pyproject.toml --no-respect-gitignore src/ test/ examples/ .github/pr-review/`，然后 `uv run python scripts/mypy_ratchet.py` | **Yes**（四项都阻断；mypy 步骤的 `continue-on-error` 已在 issue #1005 中移除） |
| **AG-UI demo (shift-left recording)** | 启动一个 `MUSELOOP_AGUI_ENABLED` 服务，驱动 viewer，录一份 GIF 产物 | **Yes** |
| **AG-UI construct demos (shift-left recordings)** | 同样的模式，用在 L2 construct 库上 | **Yes** |
| **AG-UI stock-client live (AC3)** | 用真实的第三方 AG-UI 客户端驱动这个界面 | **Yes** |
| **AG-UI operator dashboard** | `examples/ag-ui/ag-ui-operator-dashboard`：先装 tmux，再跑 `npm ci`、`test:dependencies`、`tsc`、vitest（`core/` 覆盖率下限 100%）、`vite build`，以及对着私有 museloop-server 用 `mock_cli` 终端做一次无密钥 e2e | **Yes** |
| **Agent Plugins dog-food (shift-left recording)** | 从 `examples/agent-plugins/agent-plugins-dogfood/tools` 录下插件流水线，并对漂移设门禁 | **Yes** |
| **museloop MCP Apps** | MCP Apps 构建与前端覆盖率汇总 | **Yes** |
| **Coverage ratchet** | 读 Unit Tests 3.12 的 Python 报告和 MCP Apps 的前端汇总 | **Yes** |
| **museloop MCP Apps E2E (Playwright)** | 对 `ui://museloop/*` 各视图做浏览器 e2e | **Yes** |
| **Rust TUI** (Linux x86_64 / macOS arm64) | 对 `tui/` crate 跑 `cargo test` | **Yes** |
| **Web UI Build** | 前端构建 | **Yes** |
| **AI-DLC Portfolio Example** | 示例项目构建 | **Yes** |
| **Security Scan** | Trivy | **Yes** |
| **CodeQL** | 在同一次 CI 运行里做 GitHub Actions、JavaScript/TypeScript、Python 和 Rust 的分析并上传，含 fork（需先批准工作流） | **Yes** —— 不需要构建项目；托管扫描与状态规则仍按 `SECURITY.md` 里写的执行 |
| **Dependency Security** | 完整的 npm、Bun、uv、Cargo 清单，含开发依赖和未修复的公告，按各次构建实测出的发布集合归类；另有独立的干净安装缓解检查 | **Yes** —— 发布集合里每个 HIGH/CRITICAL 发现（wheel 运行时闭包、打包的 web/MCP App/文档包、TUI crate、decision-model-host CDK 应用的运行时包）、任何位置的恶意软件公告、本次 PR 新增或改动过修复版本的工具链 HIGH/CRITICAL，或者任何扫描、完整性、发布集合错误，都会失败；只涉及工具链的其他发现会列出来，不阻断；本地要先构建各 bundle，再在装好 Trivy 的前提下跑 `scripts/security-scan.sh dependencies` |
| **Dependency Review** | `actions/dependency-review-action` 检查 PR 的依赖变化：`fail-on-severity: high` 加上被拒的许可证 `GPL-3.0`/`AGPL-3.0` | **Yes** —— 只在 CI 里跑；本地没有对应命令，而且在 fork 上会跳过（`if: github.repository == 'musey168/museloop'`），所以 fork 上跑绿并不代表这一项被验证过 |
| **Changed paths for filtered jobs** | PR 用基准分支对比被测 head，diff 读不出来就 fail closed；推 `main` 和合并队列条目会选中所有过滤型 job | **Yes** |
| **Antigravity provider tests** | provider 测试（3.11 / 3.12），按路径选中 | **Yes**（被选中时） |
| **Antigravity provider lint** | 被选中时 black 和 isort 阻断；mypy 只是建议（`continue-on-error`） | **Yes**（被选中时） |
| **Claude provider tests** | provider 测试（3.11 / 3.12），按路径选中 | **Yes**（被选中时） |
| **Claude provider lint** | 被选中时 black 和 isort 阻断；mypy 只是建议（`continue-on-error`） | **Yes**（被选中时） |
| **Codex provider tests** | provider 测试（3.11 / 3.12），按路径选中 | **Yes**（被选中时） |
| **Codex provider lint** | 被选中时 black 和 isort 阻断；mypy 只是建议（`continue-on-error`） | **Yes**（被选中时） |
| **Kiro provider tests** | provider 测试（3.11 / 3.12），按路径选中 | **Yes**（被选中时） |
| **Kiro provider lint** | 被选中时 black 和 isort 阻断；mypy 只是建议（`continue-on-error`） | **Yes**（被选中时） |
| **Transport simulator** | transport 示例（3.11 / 3.12），按路径选中 | **Yes**（被选中时） |
| **Factory simulator** | factory 示例（3.11 / 3.12），按路径选中 | **Yes**（被选中时） |
| **Docs site build** | docs 路径变动时做 Docusaurus 类型检查和构建；生产环境的 Pages 部署是另一条路 | **Yes**（被选中时） |
| **Filtered jobs gate** | 校验每个被选中的 job：只有"PR 路径没匹配上任何东西"才允许跳过 | **Yes** |
| **CI gate (advisory)** | 对 `ci.yml` 里其他所有 job 汇成一个通过/失败结论；过滤型 job 只有在变更路径命中成功且没选中它们时才允许跳过；`Dependency Review` 在上游 PR 之外可以跳过 | **Yes** —— 和上面那些 job 一样，失败会让这次 CI 运行失败。目前还没有规则集要求它（#1350 第 6 步）。 |

CodeQL 的四个语言 job 属于 `ci.yml`，所以 **Re-run all jobs** 会把它们一起重跑。
独立的 `codeql.yml` 只用于每周扫描和手动扫描；两者用同一个维护者自有的扫描 action。
已有的 PR 分支要先把当前的 `main` 工作流取过来，新的 CI 运行才会用上这套接线。
遇到合并冲突就解掉、更新分支，需要时批准 fork 的工作流，而不是仅仅重跑一次改动之前就存在的
CI 运行。声明了 **Expected** 必检项但没有对应 job，不等于有人在跑扫描。

Dependency Security 也会通过 `dependency-security.yml` 每周运行、手动触发，用的是和 CI 同一个
action。本地补丁检查通过并不能豁免一个还没修的 HIGH/CRITICAL 公告。清单产物、失败状态，
以及工作流落地后要求的必检项铺开方式，见
[`SECURITY.md`](https://github.com/musey168/museloop/blob/main/SECURITY.md#full-dependency-gate)。

> **CI 命令里的 `-m "not e2e"` 是替换掉你本地的 `addopts`，不是和它叠加。**
> #1005 之后两者是一致的：`addopts` 就是 `-m 'not e2e'`，所以本地默认跑用的标记表达式
> 和 CI 一样 —— 下面说的路径差异才是把两批测试分开的真正原因。在那次改动之前，
> `addopts` 写的是 `-m 'not e2e and not integration'`，比 CI 的标记更严，于是本地绿、CI 红
> 是可能的。如果你自己覆盖了 `-m`，要比较的是被排除的数量，不只是通过的数量。
>
> **CI 的选择范围比标记表达式看上去更窄。** 同一条命令还传了
> `--ignore=test/providers/test_kiro_cli_integration.py` 和 `--ignore=test/e2e`，
> 而 `--ignore` 优先于 `-m`：那个 Kiro provider 测试需要已登录的外部 CLI，
> **在 CI 里从不运行**。所以大多数标了 `integration` 的测试在 CI 里确实会跑 —— 但那一个不会，
> 而且 CI 里没有任何东西覆盖它。你要改它，就得自己跑。

> **mypy 是阻断的，靠棘轮机制**（issue #1005）。仓库里有一批**已知的、既有的、全仓范围的
> mypy 错误** —— 棘轮落地时是 22 个文件里的 177 个，集中在
> `services/agui/run_plane.py`、`utils/agent_profiles.py`、`utils/orchestration.py`、
> `mcp_server/server.py` 和 `services/vault/reader.py`。
> 它们按文件和错误码冻结在 [`mypy-baseline.json`](https://github.com/musey168/museloop/blob/main/mypy-baseline.json) 里，
> `scripts/mypy_ratchet.py` 只在数量**上升**时失败。因此：
> - **你的改动不能带来任何*新增*的 mypy 错误。** 看差值，不看原始计数 ——
>   `uv run python scripts/mypy_ratchet.py` 报的正是这个差值。一个文件里的新错误
>   抵不掉另一个文件里的修复；比较是按文件、按错误码来的。
> - **不要**把无关的全仓类型修复塞进功能 PR（它们该走单独的清理 PR）—— 但如果
>   你*确实*修了一些，就跑 `uv run python scripts/mypy_ratchet.py --update`
>   并提交降下来的基线。
> - **抬高基线需要评审人明确同意。** `--update` 会毫不犹豫地写上更高的数字，
>   所以除了评审没别的能拦住。优先用带理由的 `# type: ignore[code]`，理由要写在出问题的
>   那一行上。
> - **不要给 mypy 步骤加 `continue-on-error`。** 这个键就是门禁和装饰之间的全部差别，
>   而 `test/scripts/test_mypy_ratchet.py` 断言 Code Quality job 里不能出现它。
> - 仓库根目录的 `mypy.ini` 才是 mypy 真正加载的配置。`pyproject.toml` 里的
>   `[tool.mypy]` 段被它盖住了，不起作用 —— 包括它里面的 `strict = true`。

### 其他会卡住 PR 的工作流

PR 上跑的不止 `ci.yml` 一个工作流：密钥扫描、cargo-deny、各 provider 的测试套件、
两个机器人示例、文档站点和 zizmor 门禁也都算，而且没有一个容忍失败。完整表格
（每个的本地命令，以及"两个检查可能同名"这个坑）在
[`references/pr-gating-workflows.md`](references/pr-gating-workflows.md)。

## 测试上的坑

- **完整的 `uv run pytest test/` 在本地是 flaky 的** —— 它需要跑起来的服务、tmux
  和真实的 CLI 二进制，还可能撞上 OTel/gRPC 的偶发 abort。迭代时只跑**目标测试文件**，
  覆盖面交给 CI（Unit Tests job）；缺失覆盖行的权威来源是那个 job 的 `term-missing` 输出
  跟你的 diff 取交集。**但 CI 也不是完整套件** —— 它按路径排除了 `test/e2e` 和 Kiro
  provider 的集成测试（见上面的说明），所以这两个只有有人专门去跑才会被覆盖。
- **碰到 museloop 自身状态的测试，可能只在你机器上能过。** 要在一个一次性的 `HOME`
  **和**一次性的 `MUSELOOP_HOME_DIR` 下跑 —— 只改 `HOME` 不够。做法、以及这个做法
  的具体形状为什么决定了一次失败的运行会不会报成功，见
  [`references/test-isolation.md`](references/test-isolation.md)。
- **本地绿和 CI 绿是两种不同的说法，两个方向都会出现。** 本地套件可能掩盖真失败
  （见上），也可能造出 CI 从来看不到的失败（只在 macOS 上、缺可选二进制）。
  两者不一致时以 CI 为准 —— 去读 job 日志，别拿本地结果推理。
- **FastAPI `TestClient` 必须用 `base_url="http://localhost"`** —— 否则 Host 头 /
  DNS 重绑定防护会返回 `400`。
- **provider 的状态识别靠抓屏** —— provider 测试是 fixture 驱动的状态机；
  CLI 工具改了 TUI 画面时，正则和 fixture 要一起改。
- **AG-UI demo 录制器**（`examples/ag-ui/ag-ui-eventsource-viewer/tools`）需要一个与
  锁定的 `@playwright/test` 版本匹配的 Chromium `headless_shell`（`npm run
  playwright:install`），并且会自己起一个 `MUSELOOP_AGUI_ENABLED` 服务（`npm ci` 会通过
  `ffmpeg-static` 带上 ffmpeg）。在 Linux 上还要跑 `npx playwright install-deps chromium`。
  它在 CI 里是门禁，所以提交改动不要求你在本地跑它。construct demo 的录制器是它的兄弟：
  `examples/ag-ui/ag-ui-construct-demos/tools`。

## 依赖与锁文件的改动

一次锁文件改动应该只包含你打算改的那部分。这些规则来自
[#1119](https://github.com/musey168/museloop/pull/1119)，每一条都是后来重新踩坑才总结出来的。

1. **用 CI 那个 uv 重新锁，不要用本地的旧版本。** CI 的 `setup-uv` 装的是最新发行版，
   没有钉版本，所以每个改了锁文件的项目都要跑 `uvx uv@latest lock` ——
   `git ls-files '*uv.lock'` 能列出它们，而且不止根目录那一个。
   如果 `git diff uv.lock` 改动了 `revision =` 头，或者动到你根本没碰的包的标记，
   先怀疑自己的 uv：本地有一个 0.12.20 曾把 `revision = 5` 改写成 `3`，而 0.13.6 只改了
   预期中的 4 行。确认 `uvx uv@latest --version` 真的是最新的 uv 发行版。如果那个 uv 还是会
   重写这个头，就保留改动并在 PR 里说明 —— 已提交的锁文件可能是更老的 uv（比如 Dependabot 那个）
   写的，而没有任何 uv 版本能给出更安静的 diff。
2. **锁文件里的钉位保护不了 `pip install` —— 至少基础安装保护不了。** `uv.lock` 管的是
   `uv sync`，不是 pip 从发布元数据里解析出什么。不过门禁扫描的范围远不止基础安装，
   所以在断言任何事情之前先搞清楚包落在哪里：
   `uv export --frozen --no-dev --no-hashes | grep -i '^<name>=='`（grep 的是 PEP 503 归一化的
   名字 —— 小写，`_` 和 `.` 当成 `-` —— `uv export` 就是这么打印的）。匹配上了就说明
   基础安装会拿到它（检查它的 marker，如果有的话）；只靠锁文件**传递性**升级才修好的 CVE，
   还需要在 `[project].dependencies` 里加一条下限，并写注释说明 CVE 和依赖路径，
   像 `pyproject.toml` 里 `cryptography` 和 `dnspython` 那样。没匹配上？用 `--all-extras`
   再导一次；那里匹配上就说明是某个 extra，下限要写进那个 extra 的
   `[project.optional-dependencies]` 列表，而不是基础依赖（基础依赖要保持精简）。
   还是没匹配上就说明只是开发依赖，改锁文件就够了。
3. **检查构建出来的 wheel 里的下限，而不是源码里的**：`uv build --wheel --clear`，然后
   `unzip -p dist/*.whl '*.dist-info/METADATA' | grep Requires-Dist`。要保留 `--clear`
   （或者构建到新的 `--out-dir`）：裸的 `uv build` 会把之前的 wheel 留在原地，通配符会展开成
   好几个，`unzip` 只读第一个、其余当成成员名。它退出码是 11，但管道报的是 `grep` 的状态，
   于是从旧 wheel 读出来的下限看着像是通过了。
4. **本地跑依赖门禁**，用 CI 钉住的 Trivy 版本（见 `SECURITY.md`）：
   `uv run python scripts/dependency_security.py`（先在 `web/` 里跑 `npm run build`，
   在 `museloop_mcp_apps/` 里跑 `npm run build:all`，在 `docusaurus/` 里跑 `npm run build`，
   这些会记录发布集合）。发布集合里每个 HIGH 或 CRITICAL 发现都会阻断，本地缓解措施不算豁免；
   只出现在构建或测试工具链里的发现会列出来，不阻断（见 `SECURITY.md` 的
   "Shipped set and toolchain findings"）。

## 更新 Playwright 镜像的 digest

`ci.yml` 里有五个 job 跑在 `mcr.microsoft.com/playwright:v<version>-noble@sha256:<digest>`。
这个 tag 会拿每个 job 锁定的 `playwright-core` 来校验，digest 则防止重推的 tag 改变 CI 实际跑的东西；
`test/test_playwright_image_matches_lockfiles.py` 要求这五个 job 的 tag 与 digest 一致，且 digest 唯一。
Playwright 升级改了锁定版本时，tag 和 digest 要一起改：

1. 向 registry 查新 tag 的 digest（只读）。这个 tag 是多架构镜像索引，所以要钉索引的 digest，
   不是某个平台的：
   `curl -sS -D - -o /tmp/pw.json -H 'Accept: application/vnd.oci.image.index.v1+json' https://mcr.microsoft.com/v2/playwright/manifests/v<version>-noble`
   然后从响应头里读 `docker-content-digest`。
2. 拿它跟你实际收到的字节对一下：`shasum -a 256 /tmp/pw.json` 必须打印出同样的哈希。
3. 把所有写了这个镜像的 `container:` 行上的 `v<old>-noble@sha256:<old digest>` 换成新值
   （`grep -n 'playwright:v' .github/workflows/ci.yml` 能列出来），然后跑
   `uv run pytest test/test_playwright_image_matches_lockfiles.py`。

## 提 PR 前的检查清单

1. `uv run black src/ test/ && uv run isort src/ test/`（或者用 `--check` 只验证）。
2. `uv run ruff check --config pyproject.toml --no-respect-gitignore src/ test/ examples/ .github/pr-review/` —— 必须是**干净**的。
   它是阻断的，和 mypy 棘轮一样，而且完全没有可容忍的存量，所以任何一条发现都算你的。
   别对 pytest fixture 的重复导入直接上 `--fix`：ruff 看不见 pytest 会注入这个名字，
   删掉会导致收集失败（曾经把 `test/decisions` 变成 113 个错误）。在那里用
   `# noqa: F401  # <理由>`。启用的规则和推迟的规则（F811、ARG、B）写在 `pyproject.toml` 里。
3. `uv run python scripts/mypy_ratchet.py` —— 必须打印 `PASS`。这是阻断门禁；
   既有的错误没问题，新增的不行。如果它报出有改进，就再带 `--update` 跑一次，
   然后提交 `mypy-baseline.json`。
4. `uv run pytest <目标文件>` 全绿；改过的行为要有测试。
5. 碰过**任何** `.md`，就跑 `uv run python scripts/validate_markdown_links.py` ——
   一个失效的相对链接会让 Unit Tests job 挂掉，而 `skills/` 在检查范围内。
   根目录 `AGENTS.md` 指向 `docs/feature-map/` 做分领域排查；`CODEBASE.md` 给出源码树地图。
6. 碰过 `pyproject.toml` 或某个 uv 锁文件，先按
   [依赖与锁文件的改动](#依赖与锁文件的改动) 走。对 npm、Bun、Cargo 锁文件只适用第 4 条，
   即依赖门禁 —— 那一节的其余部分只针对 uv。
7. 碰过 `skills/`，就跑 `uv run python scripts/sync_skills.py`，让打包镜像保持同步
   （`test/test_skill_packaging_parity.py` 会强制这一点）。如果某个技能还会以插件包的形式
   发到 `agent-plugin/` 下，它还有*第三份*副本：用 `make agent-plugin-keep-pin`
   （`build_agent_plugin.py --keep-committed-pin`）重新构建，提交 `agent-plugin/`，
   最后跑 `make check-agent-plugin` 和 `make check-agent-plugin-links`，
   否则 Unit Tests job 里同名的那两步会变红
   （第二步的名字是"检查每个已构建的 Agent 插件包内部的链接"）。它按已提交包已经钉住的版本重建，
   因为发布工作流的 `regenerate-agent-plugin` job 会在发布之后挪动那个钉位，而贡献者的 PR 不该挪；
   它不访问 PyPI，已提交包对不上时它会带着理由拒绝执行。之后 `git diff agent-plugin/` 应该只显示
   你那一处技能改动。
8. **提交：** 只在被要求时提交；仓库要求签名就签名；标题要简洁并符合 Conventional-Commits 风格；
   永远不要强推到 `main`。
9. **开 PR，然后盯着它的 CI 跑完**，在宣布完成之前把任何红灯修掉（黄金规则 #2 和 #4）。
   用 `gh pr create` / `gh pr checks`。

## 不是你要找的？

- 编写*新的 Agent 技能*（`SKILL.md`、frontmatter、evals）→ 目前没有已发布的技能覆盖这个；
  直接照 [Agent Skills 规范](https://agentskills.io/specification) 做。
- 构建 provider / 插件 / MCP App 视图 → **museloop-provider** / **museloop-event-plugin** /
  **museloop-mcp-apps**。
- 启动或指挥运行中的 Agent 会话 → **museloop-session-management**。
