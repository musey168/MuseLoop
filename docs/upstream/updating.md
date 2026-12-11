# 更新 museloop

> 本文为上游归档快照，说明 `museloop update` 如何判断安装来源并就地升级，仅供追溯参考。

`museloop update` 就地升级 museloop。它读取 uv 的安装收据（`<uv tool dir>/museloop/uv-receipt.toml`）来判断 **museloop 是如何安装的**，然后运行真正推进这类安装的 uv 命令——因为单条命令（`uv tool upgrade`）并*不能*正确更新所有安装来源。

```bash
museloop update
```

## 为什么该命令区分安装来源

museloop 作为 [uv 工具](https://docs.astral.sh/uv/concepts/tools/)安装，uv 会把原始安装来源记入收据。不同来源需要不同的升级动作：

| 安装方式 | 收据形态 | `museloop update` 执行 | 原因 |
|---|---|---|---|
| `uv tool install git+…@main`（推荐） | `git = "…?rev=main"` | `uv tool upgrade museloop --reinstall` | uv 复用收据，包括 Git ref 和任何 `--with` 需求。`--reinstall` 刷新如 `@main` 这类会移动的 ref，而显式指定的 commit 仍保持锁定。 |
| `uv tool install museloop` | `{ name = "…" }` | `uv tool upgrade museloop` | 重新解析到最新发布版。 |
| `uv tool install 'museloop==X.Y.Z'`（或任意约束：`<`、`~=` 等） | `specifier = "…"` | `uv tool install 'museloop[<extras>]@latest' --upgrade --with …` | **任何版本约束**都可能把安装卡在低于最新发布版的位置，使 `uv tool upgrade` 变成空操作却仍报告成功；`@latest` 解除锁定到最新发布版。该命令会根据自身的参数写出新收据，因此 museloop 的 extras 和其余已记录需求都会被回传。若某一项无法回传（git、URL、editable 或 marker 条目，已不存在的 wheel 或目录，或 `[tool.options]` 下的索引设置而同时还要携带其他项，因为被携带的包及其依赖会在缺少这些设置的情况下被解析），`museloop update` 会在 uv 运行前以非零退出，并打印收据路径和可手工完成的命令。对于 editable 或已锁定的 git 条目，那条命令已经是 uv 所需的形态（`--with-editable`、`git+<url>@<ref>`，其中 `feature/x` 这类分支按 uv 记录的方式写成 `feature%2Fx`）。已不存在的 editable 检出会被点名并留作占位。wheel 或目录以 `<name> @ <path>` 形式回传，因此 uv 会拒绝一个现在装着不同项目的路径。 |
| `uv tool install .`（本地 clone） | `directory = "/path"` | *（无——仅打印指引）* | 本地源码树没有可推进的远程。`museloop update` 会提示你更新源码后重新安装。 |
| `uv tool install ./dist/x.whl` | `path = "/path/x.whl"` | *（无——仅打印指引）* | 构建好的 wheel 是冻结的产物。`museloop update` 会提示你重建后重新安装。 |
| `uv tool install --editable .` | `editable = "/path"` | *（无——仅打印指引）* | editable clone 没有可推进的远程。`museloop update` 会提示你更新源码后**用 `--editable`** 重新安装，以保留 editable 安装。 |

对本地安装，`museloop update` 以非零退出，并打印你需要自己运行的确切命令，例如对目录：

```text
update the local source, then reinstall: uv tool install /path --reinstall
(for a git checkout, first run: git -C /path pull)
```

## 需求与回退

- **uv 必须在 `PATH` 上。** `museloop update` 升级的是 uv 工具安装；它不管理 `pip install`。若 uv 缺失，它会说明并指向 [uv 的安装文档](https://docs.astral.sh/uv/)。
- **museloop 必须作为 uv 工具安装。** 若不是，`uv` 会报告安装未知，`museloop update` 会以非零退出暴露该问题——请用你实际使用的包管理器更新它。
- **缺失、不可读或格式错误的收据**会安全降级为 `uv tool upgrade museloop`，而不是抛出解析器 traceback。（对*格式错误*的收据，`uv tool upgrade` 随后可能自行拒绝并以非零退出并给出它自己的消息——例如 "missing a valid receipt"——但 `museloop update` 从不以 Python traceback 崩溃。）

## 更新之后

重启任何正在运行的 `museloop-server`，让它加载新版本：

```bash
museloop update
# then restart your server, e.g.
museloop-server
```
