# 开发指南

本文讲清楚怎么搭本地开发环境、怎么跑测试。

## 环境要求

- Python 3.11 或更高版本
- [uv](https://docs.astral.sh/uv/)：Python 包管理与虚拟环境
- Git
- 终端后端：开发与集成测试依赖 herdr-core

## 起步

### 1. 克隆仓库

```bash
git clone https://github.com/musey168/museloop.git
cd museloop/
```

### 2. 安装依赖

```bash
uv sync
```

这一步会创建虚拟环境（没有的话）、装齐运行时依赖与开发依赖（pytest、覆盖率工具、各类 linter 等）。

### 3. 验证安装

```bash
# 看命令行能不能起来
uv run museloop --help

# 跑一个小测试确认环境正常
uv run pytest test/providers/test_kiro_cli_unit.py -v -k "test_initialization"
```

## Web 界面开发

Web 界面在 `web/`，技术栈是 React + Vite + Tailwind。

```bash
cd web/
npm install

npm run dev        # 开发服务器，热更新，http://localhost:5173
npm run build      # 生产构建，产物进入 Python 包内的 web_ui/
```

> **注意**：用 `uv tool install .` 安装之前必须先构建。跳过构建会让 `web_ui/` 为空，`museloop-server` 收到任何界面请求都返回 `404 Not Found`。改完前端要重新装一遍：
>
> ```bash
> cd web && npm run build
> uv tool install --reinstall .
> ```

Vite 开发服务器把接口请求代理到 `localhost:9889`，所以前端起来之前先把 `museloop-server` 跑上。

## 跑测试

> **要录制夹具？** 编程助手的夹具来自真实命令行输出，可能夹带密钥与个人信息（包括藏在 ANSI 转义序列里的）。用一次性账号录制，提交前清掉身份与横幅行，详见 [CONTRIBUTING.md](CONTRIBUTING.md#安全录制测试夹具)。每个 PR 都会跑 gitleaks 扫描，本地可执行 `scripts/security-scan.sh gitleaks`。

**测试不会碰你真实的 home 目录。** `test/conftest.py` 在整个测试会话里把 `HOME` 指向一个临时目录，并清掉那些会重定向配置根目录的变量（`MUSELOOP_HOME_DIR`、`MUSELOOP_TMP_DIR`、`KIRO_HOME`、`CODEX_HOME`、`GROK_HOME`、各类 `XDG_*_HOME` 等），让 `~/.museloop`、`~/.gemini`、`~/.kiro` 这些路径都落在临时目录下，效果等同新开的 CI 机器。只有两样例外：

- 已经指向系统临时目录的根目录变量，例如 `MUSELOOP_HOME_DIR=$(mktemp -d) uv run pytest ...`；指向其它位置的会被清掉。
- `RUSTUP_HOME` 与 `CARGO_HOME` 保持指向你的 `~/.rustup`、`~/.cargo`，因为 `test_no_ffi_guard` 要跑 `cargo metadata`。

**测试也不会碰你正在用的终端后端。** 会话隔离由 conftest 建立：每个 `pytest -n` 进程各用一份独立目录，会话结束时清理掉测试留下的实例。

**写任何会驱动终端后端的代码或测试时**：要么显式指向一个私有的 socket 或目录，要么在环境里彻底断掉与当前会话的连接；只做一半不算隔离。永远不要在生产环境或交互终端里执行「杀掉全部会话」这类命令。`test/test_tmux_isolation.py` 守着测试框架这一侧。

跑 e2e 的会话（`-m e2e`、`-m "e2e or x"`、路径里含 `e2e` 目录、或 `test_kiro_cli_integration.py`）会保留真实 `HOME`，因为它们要驱动已登录的编程助手。`MUSELOOP_TEST_REAL_HOME=1` 对任意会话都保留真实 `HOME`，`=0` 强制隔离；单个测试可以用 `@pytest.mark.real_home` 单独声明。用 `pytest -n` 时各 worker 跟随控制进程的决定。

测试也不会为了记忆编译或 lint 去启动编程助手：除非测试自己装一个，LLM 客户端一律替成「none」。

### 单元测试

大部分测试会 mock 外部依赖，但默认命令并不是只跑单元测试：标记过滤与 CI 一致（`-m "not e2e"`），因此也会收集所有 `integration` 标记的测试，包括真的拉起 `museloop-server` 子进程的那些。集成测试的处理见下一节。

```bash
# 默认套件（标记过滤与 CI 相同）
uv run pytest -v

# 带覆盖率
uv run pytest --cov=src --cov-report=term-missing -v

# 指定文件
uv run pytest test/providers/test_claude_code_unit.py -v

# 指定测试类
uv run pytest test/providers/test_codex_provider_unit.py::TestCodexBuildCommand -v

# 内层快循环：只跑 mock，跳过 e2e 与 integration
uv run pytest -m "not e2e and not integration" -v
```

### 集成测试

集成测试要求对应编程助手的命令行已安装并登录。默认命令会收集它们，但每个模块内部都带环境检查的 `skipif`，命令行不在时会跳过而不是失败：

```bash
# 只跑某个助手的集成测试（以 Kiro CLI 为例）
uv run pytest test/providers/test_kiro_cli_integration.py -m integration -v

# 只要快循环就连集成一起排除
uv run pytest test/providers/ -m "not e2e and not integration" -v
```

命令行传入的 `-m` 会**替换**配置里的标记而不是叠加，所以想跑窄范围的纯 mock 循环，要显式写 `and not integration`。`test/test_suite_selection.py` 钉住了这条约定：它断言默认一次普通运行**会**收集 `integration` 标记的测试。

### E2E 测试

E2E 要求 `museloop-server` 在跑、命令行工具已登录、终端后端可用：

```bash
uv run pytest -m e2e test/e2e/ -v

# 只测某个助手
uv run pytest -m e2e test/e2e/ -v -k codex
```

### 跑全部测试

```bash
# 除 E2E 之外全部（pyproject.toml 的 addopts 默认就排除 e2e）
uv run pytest -v

# 同上，带全模块覆盖率
uv run pytest --cov=src --cov-report=term-missing -v

# 并行跑，快一些
uv run pytest -n auto
```

### PR 上 CI 到底跑什么

提 PR 前先本地跑一遍，这是 `.github/workflows/ci.yml` 里的原命令。它和默认命令一样用 `-m "not e2e"`，但**不是**默认命令的超集：它额外 `--ignore` 了下述两个路径（要已登录的外部命令行或真实助手），因此在 `test/` 上收集到的用例反而**更少**，且覆盖率只统计 `src/museloop`：

```bash
uv run pytest test/ \
  --ignore=test/providers/test_kiro_cli_integration.py \
  --ignore=test/e2e \
  -m "not e2e" \
  --cov=src/museloop --cov-report=term-missing -v

uv run python scripts/validate_markdown_links.py
```

### 测试标记

```bash
uv run pytest -m integration -v   # 只跑集成测试
uv run pytest -m "not slow" -v    # 跳过慢测试
uv run pytest -m asyncio -v       # 只跑异步测试
```

## 代码质量

### 格式化

```bash
uv run black src/ test/          # 格式化
uv run black --check src/ test/  # 只检查
```

### 导入排序

```bash
uv run isort src/ test/
uv run isort --check-only src/ test/
```

### 类型检查

类型检查用 mypy，并用按文件统计的棘轮对着基线卡住（见 [CONTRIBUTING.md](CONTRIBUTING.md#mypy-棘轮)）：

```bash
uv run python scripts/mypy_ratchet.py   # CI 跑的门禁
uv run mypy src/                        # 原始输出，想细看时用
```

### 一次跑完所有检查

```bash
uv run black src/ test/
uv run isort src/ test/
uv run ruff check --config pyproject.toml --no-respect-gitignore src/ test/
uv run python scripts/mypy_ratchet.py
uv run pytest -v
```

ruff 的 F841（赋值了但从未读过）不一定是死代码。它可能是本该被读的值：曾经就有一个算好的就绪标记谁都没去读，修法是去读它，而不是删掉它。删之前先想清楚谁应该读。

### 校验文档链接

```bash
uv run python scripts/validate_markdown_links.py
```

## 开发流程

1. 建分支

   ```bash
   git checkout -b feature/your-feature-name
   ```

2. 改代码，源码在 `src/museloop/`
3. 加或改测试，测试在 `test/`
4. 本地跑测试

   ```bash
   uv run pytest -v

   uv run pytest test/ --ignore=test/providers/test_kiro_cli_integration.py \
     --ignore=test/e2e -m "not e2e" --cov=src/museloop \
     --cov-report=term-missing -v
   ```

5. 跑质量检查

   ```bash
   uv run black src/ test/
   uv run isort src/ test/
   uv run ruff check --config pyproject.toml --no-respect-gitignore src/ test/
   uv run python scripts/mypy_ratchet.py
   ```

6. 提交并推送

   ```bash
   git add .
   git commit -m "feat: 描述这次改动"
   git push origin feature/your-feature-name
   ```

7. 在 GitHub 上开 PR，CI 会自动跑测试与质量检查。

## CI/CD

### 综合流水线（`ci.yml`）

在推送到 `main`、面向 `main` 的 PR、以及合并队列上触发：

- **单元测试**：Python 3.11 / 3.12 矩阵，带覆盖率
- **代码质量**：black、isort、ruff、mypy，全部阻塞；mypy 走按文件的棘轮
- **安全扫描**：Trivy 文件系统扫描。仓库里存在任何等级的密钥、或存在可修复的 CRITICAL / HIGH / UNKNOWN 漏洞即失败；可修复的 MEDIUM、LOW 只上报到 Security 页不阻塞（见 [SECURITY.md](SECURITY.md)）
- **依赖安全**：完整扫描 npm、Bun、uv、Cargo 的锁定图（含开发依赖与尚未修复的公告）。随包分发范围内的任一 HIGH/CRITICAL、任何位置的恶意软件公告、PR 引入且可修复的工具链 HIGH/CRITICAL，以及任何扫描或补全错误都阻塞；其余只在工具链层面的问题上报不阻塞
- **依赖评审**：PR 上的许可证与漏洞检查
- **按路径过滤的任务**：PR 上由 `changed-paths` 按改动路径选择四个助手的测试/静态检查与文档构建；`main` 推送与合并队列全跑，`filtered-gate` 在 `ci-gate` 前核对结果

### 助手专项任务（按路径触发）

| 任务 | 测什么 | 触发路径 |
|---|---|---|
| `provider-antigravity`、`provider-antigravity-lint` | `test_antigravity_cli_*.py` | `providers/antigravity_cli.py` 及其测试与夹具 |
| `provider-claude`、`provider-claude-lint` | `test_claude_code_*.py` | `providers/claude_code.py` 及其测试 |
| `provider-codex`、`provider-codex-lint` | `test_codex_*.py` | `providers/codex.py` 及其测试与夹具 |
| `provider-kiro`、`provider-kiro-lint` | `test_kiro_cli_*.py` | `providers/kiro_cli.py` 及其测试与夹具 |

每个都跑单元测试（Python 3.11 / 3.12）与阻塞式的 black / isort 检查，mypy 只提示不阻塞。

### 文档站点（`gh-pages.yml`）

文档路径变化时，`ci.yml` 会在 PR 上构建 Docusaurus 站点。`gh-pages.yml` 在推送到 `main` 时构建，默认只在 `musey168/museloop` 本仓库**部署**：Fork 没有开启 Pages，部署会 404。Fork 维护者想部署，需要在自己的 Fork 里开启 GitHub Pages，并把仓库变量 `DEPLOY_DOCS_PAGES` 设为 `true`。

## 用真实助手调试

集成测试驱动真实助手进程，所以对应命令行必须装好并登录（以 Kiro CLI 为例）：

```bash
which kiro                                # 确认在 PATH 上
kiro --help                               # 确认已登录，各助手的登录方式见其官方文档
uv run pytest test/providers/test_kiro_cli_integration.py -m integration -v
```

任何带 `<provider>_integration.py` 的助手都是同一套做法，换二进制名和测试文件名即可。

## 常见问题

### Web 界面返回 404

界面资源是构建产物，不进仓库。`museloop-server` 起来了但浏览器返回 `{"detail":"Not Found"}`，说明装进包里的 `web_ui/` 是空的：

```bash
cd web && npm install && npm run build
cd ..
uv tool install --reinstall .
```

### 导入报错

```bash
uv sync
# 还不行就重建虚拟环境
rm -rf .venv
uv sync
```

### 测试失败

```bash
uv run pytest -vv                          # 更详细的输出
uv run pytest test/path/to/test.py::test_name -vv
uv run pytest -s                           # 显示 print
```

### 覆盖率

```bash
uv run pytest --cov=src --cov-report=html   # 生成 htmlcov/index.html
uv run pytest --cov=src --cov-report=term-missing
```

## 新增依赖

```bash
uv add package-name                    # 运行时依赖
uv add "package-name>=1.0.0"           # 带版本约束
uv add --dev package-name              # 开发依赖
```

## 目录结构

```
museloop/
├── src/
│   ├── museloop/                   # 主源码
│   │   ├── api/                    # FastAPI 服务
│   │   ├── cli/                     # 命令行
│   │   ├── clients/                 # 数据库与终端客户端
│   │   ├── mcp_server/              # 会话内 MCP 服务
│   │   ├── models/                  # 数据模型
│   │   ├── providers/               # 编程助手适配器
│   │   ├── services/                # 业务服务
│   │   └── utils/                   # 辅助函数
│   └── museloop_workflow/           # 工作流包
├── test/                            # 测试
│   ├── api/  cli/  clients/  e2e/  mcp_server/
│   ├── models/  providers/  services/  utils/
├── web/                             # Web 界面
├── docs/                            # 规格与上游文档
├── pyproject.toml                   # 项目配置
└── uv.lock                          # 依赖锁定
```

## 相关文档

- [README.md](README.md)
- [CONTRIBUTING.md](CONTRIBUTING.md)：贡献流程与硬性要求
- [CODEBASE.md](CODEBASE.md)：代码地图
- [uv 文档](https://docs.astral.sh/uv/)
- [pytest 文档](https://docs.pytest.org/)
