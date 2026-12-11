# museloop-contributing 参考页：非 `ci.yml` 的 PR 门禁

从 `SKILL.md` 挪出来的；现在这张表在这里，`test/test_museloop_contributing_skill_accuracy.py`
读的是 `SKILL.md` 加上这个目录，把每一行都钉在工作流文件本身。改表格时保持它和工作流
说的对得上。

PR 会按路径选中过滤型 job；推 `main` 和合并队列条目会跑所有过滤型 job。
这些过滤型 job **不要求**"只合并不失败的 PR"：后面的队列条目不会跳过之前已经失败过的 job。

## 其他会卡住 PR 的工作流

PR 上跑的不止 `ci.yml` 一个工作流。下面这些和它一起跑，而且没有一个设置了 job 级的
`continue-on-error`，所以它们跑的每个检查都是阻断的。
`test/test_museloop_contributing_skill_accuracy.py` 把这张表钉在工作流文件上。

| 工作流 | PR 上的检查 | 运行范围 | 是否阻断 |
|----------|------------------|---------|-----------|
| **Secret Scan** (`secret-scan.yml`) | `gitleaks`、`gitleaks config tests` | 面向 `main` 的每个 PR | **Yes** —— 配置测试本地可以跑 `uv run pytest test/test_gitleaks_config.py`；扫描本身是对 PR 的提交跑 `gitleaks detect --config .gitleaks.toml` |
| **cargo-deny** (`cargo-deny.yml`) | `cargo-deny (advisories, licenses, bans, sources)` | 面向 `main` 的每个 PR | **Yes** —— 本地是 `cargo deny --manifest-path tui/Cargo.toml --locked check`（全局参数放在子命令前面，和这个 action 的传法一致） |
| **Actions Security** (`zizmor.yml`) | `zizmor` | 面向 `main` 的每个 PR | **Yes** —— zizmor 1.30.1 扫 `.github/`，Medium 及以上算问题；本地是 `uvx zizmor==1.30.1 --collect=all --min-severity medium --offline --config .github/zizmor.yml .github/`。已接受的问题和理由写在 `.github/zizmor.yml` 里；要改就改工作流或在那里加一条带理由的记录，绝不要用内联忽略 |
| **Docs site** (`gh-pages.yml`) | `build` | 仅限改动 `docusaurus/**`、`patches/**`、`vendor/**`、`scripts/test-braces-security.cjs`、`examples/robotics/cross-zone-transport/images/**`、`examples/robotics/hierarchical-factory/images/**` 或工作流本身的非 main 分支 PR | **Yes** —— 部署只走 push；指向 `main` 的 PR 用 CI 的文档构建 |

> **provider 检查现在跑在 `ci.yml` 里。** 那四对按路径选中的 provider test/lint
> 由 PR 指向 `main` 时的 `filtered-gate` 和汇总的 `ci-gate` 检查。
