# PII / 密钥泄露响应与 Git 历史清洗操作手册

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

当密钥或 PII 落进仓库——在某个分支上、在一个 PR 里、还是在 `main` 上——该怎么做。
指导原则：**轮换/吊销才是修复手段；重写历史只能减少已泄露密钥的暴露面，永远不能
替代对它的轮换。** 假设任何密钥在推送出去的那一刻就已经被记录了。

[SECURITY.md](../../SECURITY.md) 引用了这份手册。预防措施（把大多数泄露挡在门外的
密钥扫描器）记录在那份文档和 [`.gitleaks.toml`](../../.gitleaks.toml) 里。

## 0. 先分诊——严重程度决定响应方式

| 泄露类型 | 需要轮换/吊销？ | 需要重写历史？ | 备注 |
|---|---|---|---|
| 有效凭据（API key、token、私钥、密码） | **要——立刻，第一优先** | 轮换之后要 | 一旦进了已推送的提交，就假定已被攻破。 |
| 内部主机名 / 基础设施细节 | 视情况 | 通常不需要 | 评估暴露面；往往只是往后别再提交就行。 |
| 个人 PII（邮箱、姓名） | 不适用（无法轮换） | 很少——只在对方要求或法律需要时 | 往后删除；通知本人；权衡重写成本。 |
| 合成/示例数据（`user@example.com`、`AKIAIOSFODNN7EXAMPLE`） | 不用 | 不用 | 不算泄露。 |

**黄金法则：** 先轮换/吊销。在公开仓库上重写历史成本很高，而且永远不能让已经暴露的
有效密钥重新变得安全——只有轮换能做到。

## 1. 遏制（几分钟内）

1. 在源头（云控制台、token 设置、密钥权威机构）**轮换/吊销**泄露的凭据。
   优先做这件事。
2. 如果某个定时部署或工作流可能继续外泄，先暂停它。
3. 按 [SECURITY.md](../../SECURITY.md) 开一个私密安全公告 / 通知维护者。
   **不要**在公开 issue 或 PR 评论里披露密钥值。

## 2. 评估影响范围

```bash
# Read the value once via a hidden prompt so it never lands in shell history.
# Pipe it to git from stdin (never as an argv arg, which `ps` would expose).
read -rs -p 'Leaked value: ' SECRET; echo

# Commits + paths that contain the string. -l = list matching blobs only (path,
# no matching line — so the secret itself is never printed); -F = fixed string;
# -f - = read the pattern from stdin. Output rows are "<commit>:<path>".
# NOTE: $(git rev-list --all) expands as arguments. For repos with >100k
# commits this can hit shell ARG_MAX; if so, pipe through xargs:
#   git rev-list --all | xargs git grep -lF -f <(printf '%s' "$SECRET")
printf '%s' "$SECRET" | git grep -lF -f - $(git rev-list --all) | sort -u > /tmp/hits.txt
cut -d: -f1 /tmp/hits.txt | sort -u   # offending commits
cut -d: -f2- /tmp/hits.txt | sort -u  # offending paths
rm -f /tmp/hits.txt
unset SECRET

# For each offending commit, find which branches and tags reach it:
git branch --all --contains <commit>
git tag --contains <commit>
```

记录受影响的**文件、提交、分支和标签**——你需要分支和标签清单才能确定完整的
影响半径，以及第 5 步里哪些东西必须重切。
（`git grep -l` 故意不输出匹配行，这样密钥值永远不会被回显到终端或 CI 日志里。）

## 3. 重写之前先协调

- 重写默认分支会改变所有下游 SHA，并**破坏每一个现有的克隆、fork 和未关闭的 PR**。
  先拿到维护者的签字。
- 宣布一个短暫冻结窗口；请贡献者暂停推送。

## 4. 执行清洗（优先用 `git filter-repo`）

```bash
# Fresh mirror clone — never rewrite your working clone.
git clone --mirror git@github.com:musey168/museloop.git museloop-scrub
cd museloop-scrub

# a) Redact a string everywhere. Keep the secret out of shell history AND out of
#    process args (`ps`): read it from a hidden prompt into a mode-0600 file.
#    An idempotent cleanup, trapped on INT/TERM/EXIT, removes the plaintext even
#    if filter-repo is Ctrl-C'd; we also delete it explicitly the moment
#    filter-repo finishes. One `OLD==>NEW` per line.
repl="$(mktemp)"; chmod 600 "$repl"
cleanup() { [ -n "${repl:-}" ] && { shred -u "$repl" 2>/dev/null || rm -f "$repl"; }; repl=; }
trap cleanup INT TERM EXIT            # covers Ctrl-C, kill, and normal exit
read -rs -p 'Leaked value to redact: ' SECRET; echo
printf '%s==>REDACTED\n' "$SECRET" > "$repl"
unset SECRET                          # drop it from the shell environment
git filter-repo --replace-text "$repl"
cleanup; trap - INT TERM EXIT         # remove plaintext now; clear the trap

# b) OR purge whole files/paths from all history (no secret on disk at all):
git filter-repo --path path/to/leaky-file --invert-paths

# Verify the secret is gone from all history. -F = fixed string, -f - reads the
# pattern from stdin, -q suppresses the matching line so the secret is never
# echoed. git grep exits 0 = FOUND, 1 = absent, >1 = ERROR — distinguish all
# three so an error (e.g. a bad ref, exit 128) is never misread as "clean".
# (Same ARG_MAX note as above applies for very large repos.)
read -rs -p 'Value to verify absent: ' CHECK; echo
printf '%s' "$CHECK" | git grep -qF -f - $(git rev-list --all); rc=$?
unset CHECK
case "$rc" in
  0) echo "STILL PRESENT — do not publish" ;;
  1) echo "clean" ;;
  *) echo "ERROR running git grep (exit $rc) — verify manually before publishing" ;;
esac
```

`git filter-branch` 已废弃——别用。BFG Repo-Cleaner
（`bfg --replace-text` / `--delete-files`）是可以接受的替代方案。

> **注意：** `git filter-repo` 按设计会移除 `origin` remote（防止你手滑推上去一份改了一半
> 的历史）。发布前要把它加回来。

## 5. 发布重写后的历史

```bash
# filter-repo dropped 'origin' — re-add it, then force-push all refs from the mirror.
git remote add origin git@github.com:musey168/museloop.git
git push --force --mirror origin   # after maintainer sign-off
```

预期结果与坑：

- **`refs/pull/*` 报错是预期内的、可以忽略。** GitHub 会通告 PR refs，但它们是
  **只读**的——`--mirror` 会尝试更新它们并打印
  `[remote rejected] refs/pull/... (deny updating a hidden ref)`。忽略这些。
  **其他每一个 ref（分支、标签）都必须成功**——如果某个分支推送被拒，那才是真正的问题，
  而不是 PR refs。
- `main` 上的**分支保护**会拒绝强制推送。临时放宽保护规则（或用管理员覆盖），
  推送，然后**立刻重新启用**。
- **删除/重切受影响的标签和 release**——它们钉在旧 SHA 上，release 附件仍然可能引用
  清洗前的提交。
- **联系 GitHub Support**，清掉旧提交和 PR diff 的缓存视图，并 GC 不可达对象——
  单靠强制推送，旧 SHA 还会通过 API / PR 时间线在 API 上留存一段时间。

## 6. 所有人重新同步

重写历史意味着每个现有的克隆、fork 和未关闭的 PR 现在都基于已经不存在的提交。
**普通的 `git pull`/merge 会把被移除的历史重新带回来**——所以不能这么用。

- **最简单也最安全：重新克隆。** 让贡献者删掉他们的克隆，重新克隆一份。
- **如果想保留本地工作**，把它 rebase 或 cherry-pick 到重写后的分支上——绝不要 merge：
  ```bash
  git fetch origin
  git rebase --onto origin/main <old-base> <your-feature-branch>
  ```
- **未关闭的 PR** 在关闭/重开时不会自动 rebase。每位作者必须把自己的分支 rebase 到
  重写后的基线（如上）并强制推送，或者从刚 rebase 过的分支重新打开 PR。仍指向清洗前
  提交的陈旧分支和标签也必须一并删除或 rebase，否则它们会重新暴露密钥。
- **fork 是你改不了历史的独立仓库。** 每个 fork 的历史里都保留着那个泄露的提交；向
  规范仓库强制推送不会影响它们，而你也没有权限去清理别人的 fork。请 fork 的所有者
  重新同步（或删掉）他们的副本，但要把它当成尽力而为——这也是泄露的凭据必须
  **轮换**、而不能只是清洗的又一个原因：你无法保证密钥没有残留到它流经的每一个 fork。

## 7. 事后处理

- 确认凭据已经彻底轮换，旧的那个已失效。
- 新增或扩展扫描器规则，让这个特定模式今后能被抓到
  （见 [`.gitleaks.toml`](../../.gitleaks.toml)）。
- 写一份简短的事故复盘：泄露了什么、怎么泄露的、影响半径、多久完成轮换。

## 预防（常态）

- **CI 里的密钥扫描。** gitleaks 在每个 PR 上（按提交区间）以及每周对全量历史
  跑一遍——见
  [`.github/workflows/secret-scan.yml`](../../.github/workflows/secret-scan.yml)
  和 [`.gitleaks.toml`](../../.gitleaks.toml)。本地可以用
  `scripts/security-scan.sh gitleaks` 运行。
- **可选的 pre-commit 钩子。** [`.pre-commit-config.yaml`](../../.pre-commit-config.yaml)
  接上了 gitleaks 的暂存区差异扫描（`gitleaks git --staged`），这样密钥在进入提交前
  就能被发现。用 `pre-commit install` 开启。CI 才是兜底，所以这个钩子是便利措施，
  不是必需项。
- **录制测试素材的卫生规范**——见
  [CONTRIBUTING.md](../../CONTRIBUTING.md#安全录制测试夹具)：
  在合成/一次性账号上采集真实 CLI 素材，提交前清洗掉任何登录/banner 行。
- **运行时脱敏器**（`src/museloop/services/secret_gate.py`）
  在运行时从内存写入和归档导出中剥离凭据形状，也从每条前往智能体的 Obsidian
  金库笔记上剥离：一条 `secret_gate: "warn"` 映射会为含密钥的笔记建立索引，但召回和
  注入时提供的是 `[REDACTED:<pattern>]`，除非该笔记带有按发现项的
  `museloop.secret_ok` 接受标记（模式名加上匹配片段的 SHA-256）。参见
  [obsidian-vault.md](obsidian-vault.md#密钥处理)。
