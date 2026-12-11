# 设计：清除 GHSA-5p4m-2wfm-xmqj（js-yaml），并让 Security Scan 日志记录发现的问题

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#568](https://github.com/musey168/museloop/issues/568)
**需求：** [requirements.md](requirements.md)
**状态：** 已定规格，尚未实现。

---

## 目录

1. [概述](#概述)
2. [对 issue 原稿的修正](#对-issue-原稿的修正)
3. [在系统中的位置](#在系统中的位置)
4. [文件布局](#文件布局)
5. [接口](#接口)
6. [算法](#算法)
7. [错误处理](#错误处理)
8. [决策与取舍](#决策与取舍)
9. [测试策略](#测试策略)
10. [手工验证](#手工验证)
11. [开放问题](#开放问题)

---

## 概述

`docusaurus/package-lock.json` 里的三行把 `js-yaml` 从 `4.3.0` 升到 `4.3.1`，清掉了仓库
唯一一条未决的代码扫描告警，解除 `main` 和每个未合并 PR 上的 `Security Scan` 阻塞。
与此同时，两处文档界面错误描述了这个闸门的严重级别条件，也一并修正；扫描 job 还会
多出一个表格格式的步骤，这样下次失败时日志里会自己报出名字，而不必再调一次 API 去
查是什么出了问题。

## 对 issue 原稿的修正

### 改变代码行为的修正

**C-1 —— `npm update js-yaml` 在这里可行，但 issue 给出的理由并不完整，而这个理由
很关键。**

issue 的论证是「修复之所以安全，是因为『所有声明的约束都是 `^4.1.0`，本来就接受打过
补丁的 `4.3.1`』」。这句话没错（P-13），但不充分：#551 用的完全是同一套论证
（`ajv` 声明 `fast-uri: ^3.0.1`，本来就接受 `3.1.5`），而 `bun update` 仍然在原地留下
了一份**嵌套的**有漏洞副本，最后不得不在 PR #552 里加一条 `package.json` 的
`overrides` 条目。

*证据：* 枚举 `Object.keys(lock.packages)` 恰好得到一个匹配项，
`node_modules/js-yaml`（P-12）—— npm 把五个 `^4.1.0` 的依赖方全部提升到了同一个节点
上，所以不存在嵌套副本供 `npm update` 漏掉。实际跑一遍验证：8 行 diff，
`package.json` 未被改动（P-11）。我也用基于 `overrides` 的替代方案构建并做了 diff ——
**lockfile 逐字节相同**（DR-1）。

*后果：* issue 给的命令照写就是对的；采用它。但验收标准必须是「恰好一个
`js-yaml` 节点，版本为 4.3.1」（任务 1 的 AC），而不是「约束允许它」—— 否则这份规格
就会认可 #551 时通过的那次同样的检查，并交付一棵有漏洞的依赖树。

**C-2 —— Security Scan 闸门并不是按 `CRITICAL,HIGH` 运行的，所以 issue 给的验证命令
检查的是一个比闸门更弱的条件。**

*证据：* 在锁定的 SHA `57a97c7e`（标签 `v0.35.0`）上，`entrypoint.sh:76-83` 在
`format` 为 `sarif` 时会 `unset TRIVY_SEVERITY`。run 31177773018 的实时日志先打印
`Building SARIF report with all severities`，接着打印
`Running Trivy with options: trivy fs .` —— 没有 `--severity`（P-8）。

*后果：* `tasks.md` 里每一项验收检查都是在严重级别未设置的情况下跑的。一条 MEDIUM
或 LOW 的发现就会让这个 job 失败，而 issue 给的复现命令根本不会显示它。注意 PR #552
的 commit message 里已经把这个行为记录下来了（针对 postcss 的那个 MEDIUM）—— 所以这是
在重新发现一个从未写进仓库文档的已知陷阱，而 C-3 修的就是它。

**C-3 —— 仓库自己的文档写的是错误的扫描命令。**

`SECURITY.md:102` 写的是 `trivy fs --scanners vuln --severity HIGH,CRITICAL .`，而
`scripts/security-scan.sh:31-35` —— 它第 24 行的 echo 字符串自称「与 CI 一致」——
传的是 `--severity CRITICAL,HIGH`。

*证据：* 同 C-2。这个包装脚本声称要与 CI 对齐，而在决定通过/失败的那个维度上这个
说法是假的。

*后果：* FR-6。这是 issue 没有要求的改动；但它正是让 issue 自己的复现章节出错的那个
机制，所以只修实例而不修来源，会让下一个贡献者重新发现一遍。

**C-4 —— 文档命令里的 `--scanners vuln` 又一次悄悄收窄了闸门。**

CI 不传任何 `scanners` 输入，所以 Trivy 跑的是默认集合。run-31177773018 的日志里同时
出现 `[vuln] Vulnerability scanning is enabled` **和** `[secret] Secret scanning is
enabled`。`SECURITY.md:102` 里的 `--scanners vuln` 关掉了 secret 扫描，于是一个 Trivy
能发现的密钥会让 CI 失败，却能通过文档里写的本地检查。

*证据：* job 日志中以 `INFO [secret]` 开头的行。我这次无限制扫描确认目前没有密钥类
发现（P-9），所以眼下没有东西被藏起来。

*后果：* 并入 FR-6 —— 修正后的包装脚本不能传 `--scanners`。

**C-5 —— 跑文档里的本地扫描会弄脏一个被追踪的 lockfile。**

`scripts/security-scan.sh:30` 跑 `uv export --format requirements-txt`。在 uv 0.9.4
上这会**重写 `uv.lock`**：16 处新增 / 16 处删除，其中包括把 `museloop` 的版本从
`2.4.1`（与 `pyproject.toml:3` 一致）改回 `2.4.0`。

*证据：* P-18 —— 复现了两次；每次 `git status` 都显示 ` M uv.lock`。脚本在退出时
删掉了 `requirements.txt`（第 36 行），却从来不还原 `uv.lock`。

*后果：* NFR-3，以及任务 3 验收标准里的一条 `git status` 断言。一个贡献者在提交
安全补丁之前跑了仓库自己的安全包装脚本，离把一个无关的版本降级一起发出去只差一个
`git add -A`。

*解决：* 现在包装脚本的 export 传 **`--frozen`**，它只读 lockfile 而不重写它 ——
实测输出完全相同（1837 行），工作树保持干净。事实证明这是必需而非可选：只要 export
还会改动一个被追踪的文件，T3 的「跑完包装脚本后工作树干净」标准就不可能达到，而把
`git checkout -- uv.lock` 写成补救办法，等于让陷阱继续武装着等那个忘记它的人。
**`ci.yml:752`** 处完全相同的调用保持原样 —— 在临时检出上无害；见 OQ-3。

### 只改文档的修正

**C-6 —— issue 说的「每个未合并 PR 都继承红色」目前并不成立，原因是时序造成的假象。**

*证据：* `gh pr checks 567` 和 `gh pr checks 566` 都显示 `Security Scan  pass`。
它们的 run 创建于 2026-08-06T23:59:58Z 和 2026-08-07T01:43:04Z —— **早于**那条告警
（2026-08-07T04:24:47Z），也早于 Trivy 的数据库收录该通告。

*后果：* 只改文档。这个说法对未来是对的、对当下是错的：那两个 PR 带着一个过期的
绿色，下次运行就会变红。值得精确地说明，因为「每个 PR 都是红的」会诱使人去查一个，
看到绿色，然后断定这个 issue 已经过时。

**C-7 —— 该通告没有 CVE，而它所派生的上游通告是 MEDIUM，不是 HIGH。**

*证据：* `gh api advisories/GHSA-5p4m-2wfm-xmqj` → `cve_id: None`、
`severity: high`，CVSS `3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H` = 7.5，CWE-407。
`gh api advisories/GHSA-724g-mxrg-4qvm` → CVE-2026-59870、**`severity: medium`**。

*后果：* 只改文档。issue 称它「与 CVE-2026-59870 是同一个弱点」，这在代码层面准确，
在评级层面有误导性 —— 同一个缺陷在 5.x 上被打成 MEDIUM，在 3.x/4.x 上被打成 HIGH。
不要在 commit message 里把「CVE-2026-59870」写成这条告警的标识符；该通告没有 CVE。

**C-8 —— 暴露面比「任何解析不可信 YAML 的消费者」要窄：必须显式出现 `!!omap` 标签。**

*证据：* `omap` 位于 `lib/schema/default.js` 的 `explicit:` 列表里，而不是 `implicit:`
（P-4）。实测：32000 条带 `!!omap` 标签的条目 = 655.9 ms；逐字节相同但不带标签的条目
= 49.2 ms —— 没有二次项。而且在仓库里 `grep -rn '!!omap'` 返回**零**个命中（P-20）。

*后果：* 只改文档，但它让 issue 的说法更精确。issue 里「一个不做任何选项的普通
`yaml.load(input)` 就会中招；不需要自定义 schema」这话就「该标签*默认可用*」而言
是对的，也很容易被读成「任何 YAML 都会中招」，而那是错的。这个标签通过 markdown
frontmatter 是可以触达的 —— 在映射键下面嵌套一个 `items: !!omap` 在 n=32000 时仍要
631 ms（P-6）—— 所以一条「贡献不可信文档」的路径是真实存在的。只是今天还不存在。

### 核对后确认无误的部分

- 有漏洞的函数、机制，以及 O(n²) 的说法：完全准确（P-1、P-5）。
- `4.3.1`（4.x）与 `3.15.1`（3.x）作为修复版本：准确，通告里的版本范围也印证了它们。
- 五个依赖方及其 `^4.1.0` 约束：五个都逐一验证过，列表完整。
- 「是 Docusaurus 文档站，不是发布的包」：已确认 —— 另外十个 lockfile 都不带
  `js-yaml`，无限制扫描在它们里面也什么都没发现。
- 「唯一一条未决的代码扫描告警」：准确，API 只返回一条。
- 「`Security Scan` 是唯一失败的 job」：准确（P-16）。
- `format: 'sarif'` 幽灵失败的诊断：准确（P-15）。
- 复现命令确实会打印出那条发现：已验证。

## 在系统中的位置

```
                    ┌───────────────── in scope ──────────────────┐
                    │                                             │
  advisory DB       │  docusaurus/package-lock.json               │
  (GitHub/Trivy)    │    node_modules/js-yaml  4.3.0 → 4.3.1      │   ← Task 1
        │           │                                             │
        │ publishes │        ▲ hoisted, single node (P-12)         │
        ▼           │        │                                     │
  ┌───────────┐     │  ┌─────┴──────────────────────────────┐      │
  │  Trivy    │─────┼─▶│ 5 declared dependents, all ^4.1.0  │      │
  │ fs scan   │     │  │  @11ty/gray-matter                 │      │
  └─────┬─────┘     │  │  @docusaurus/plugin-content-docs   │      │
        │           │  │  @docusaurus/utils                 │      │
        │ SARIF     │  │  @docusaurus/utils-validation      │      │
        ▼           │  │  cosmiconfig                       │      │
  Security tab      │  └────────────────────────────────────┘      │
  + alert #201      │                                             │
        ▲           │  .github/workflows/ci.yml  (security job)   │   ← Task 2
        │           │    + table step, log-visible findings       │
        │           │                                             │
        │           │  scripts/security-scan.sh + SECURITY.md     │   ← Task 3
        └───────────┼──── severity condition corrected ───────────┘
                    │                                             │
                    └─────────────────────────────────────────────┘

  ══════════════ trust boundary ══════════════
  All five consumers run at STATIC-SITE-BUILD time, parsing repo-authored
  markdown frontmatter and Docusaurus config. No request path; no untrusted
  input (P-19). And no `!!omap` tag exists in the tree (P-20), so the
  quadratic branch is not reached at all today.

  NOT in scope: the shipped museloop package. uv.lock,
  tui/Cargo.lock, web/, museloop_mcp_apps/, examples/** carry no js-yaml.
```

## 文件布局

| 文件 | 状态 | 原因 |
|---|---|---|
| `docusaurus/package-lock.json` | 修改 | FR-1。P-11 里的那三行。整个依赖修复。 |
| `.github/workflows/ci.yml` | 修改 | FR-8、FR-9。在现有的 `security` job 里加第二个 Trivy 步骤。 |
| `scripts/security-scan.sh` | 修改 | FR-6、C-3、C-4。这个包装脚本声称与 CI 一致，实际并不一致。 |
| `SECURITY.md` | 修改 | FR-6、C-3、C-4。散文里的同一个缺陷。 |
| `docs/issues/568-js-yaml-omap-dos/{requirements,design,tasks}.md` | 新增 | 本规格。遵循 `docs/issues/345-okf-export-import/` 确立的 `docs/issues/<n>-<slug>/` 约定。 |

**有意不改的：** `docusaurus/package.json`（FR-2 —— 一条 `overrides` 条目产出的是
逐字节相同的 lockfile，所以它纯属负担；见 DR-1）。`DEVELOPMENT.md:259` 写着「Trivy
vulnerability scanner（CRITICAL/HIGH）」—— 与 C-3 同样的错误描述，但它是一行 CI 摘要
表格，不是谁会照着执行的指令；修正它被并入任务 3 作为改一个词的编辑，而不是让它与
`SECURITY.md` 保持不一致。

## 接口

没有代码接口变化。真正变化的行为契约是那个 workflow 步骤，以要加入
`.github/workflows/ci.yml` 的 `security` job 的实际 YAML 给出，位置在现有扫描器步骤
之后、SARIF 上传之前：

```yaml
      # FR-8: the SARIF step above writes findings to a FILE, so a failing scan
      # logs an exit code and names nothing — diagnosing #568 took an out-of-band
      # `gh api .../code-scanning/alerts` call to learn what had failed. This step
      # re-runs the same scan in table format so the finding appears in the log.
      #
      # `if: failure()` — runs only when the gate above fails, so a green run pays
      # nothing. `exit-code: '0'` — this step must not be the one that fails the
      # job; the gate above already did, and a second failure would obscure which
      # step is authoritative.
      #
      # No `severity:` input, matching the effective gate: trivy-action's
      # entrypoint.sh unsets TRIVY_SEVERITY whenever format is sarif, so the step
      # above scans at ALL severities. Passing CRITICAL,HIGH here would print a
      # narrower set than the one that failed the build — and could print NOTHING
      # while the job is red.
      - name: Show Trivy findings in the log
        if: failure()
        uses: aquasecurity/trivy-action@57a97c7e7821a5776cebc9bb87c984fa69cba8f1  # v0.35.0
        with:
          scan-type: 'fs'
          scan-ref: '.'
          format: 'table'
          ignore-unfixed: true
          exit-code: '0'
```

这个 action 的 SHA 必须与现有步骤的锁定值相同（`57a97c7e…`），这样两个步骤才会观察到
完全相同的解析语义，仓库也只需要考虑一个 Trivy 版本。

## 算法

`trivy-action` 内部解析严重级别的顺序，而这正是新增步骤省略 `severity:`、以及每一项
验收检查都把它 unset 掉的原因：

```
# action.yaml:218 — the input is always exported, defaulted if absent
TRIVY_SEVERITY := INPUT_SEVERITY or "UNKNOWN,LOW,MEDIUM,HIGH,CRITICAL"

# entrypoint.sh:76-83 — THEN, after the export, format is consulted
if TRIVY_FORMAT == "sarif":
    if INPUT_LIMIT_SEVERITIES_FOR_SARIF != "true":
        unset TRIVY_SEVERITY          # ← the CI job's path; the input is DISCARDED
        log "Building SARIF report with all severities"

# entrypoint.sh:87-90
run: trivy <scanType> <scanRef>       # no --severity flag ever appears in argv
exit with returnCode                  # non-zero iff TRIVY_EXIT_CODE and findings
```

这个顺序是关键：unset 发生在 export **之后**，所以 job 的 `with:` 块里明明写着
`severity:` 输入（而且被回显进日志 —— run 31177773018 打印了
`severity: CRITICAL,HIGH`），它对扫描却没有影响。读 workflow 文件、甚至读 job 日志里
的参数回显，都会得到错误答案；只有上面的顺序才能给出正确答案。

对修复方案的含义，以复现步骤的伪代码表示：

```
# WRONG — what the issue and SECURITY.md say. Narrower than the gate.
trivy fs --scanners vuln --severity CRITICAL,HIGH --ignore-unfixed docusaurus/

# RIGHT — what the gate evaluates.
TRIVY_IGNORE_UNFIXED=true TRIVY_PKG_TYPES=os,library trivy fs .
#   severity: unset          → all severities, per the unset above
#   scanners: unset          → vuln AND secret, per the job log
#   scan-ref: "."            → whole repo, not docusaurus/ alone
#   pkg-types: os,library    → action.yaml:217 default
```

## 错误处理

| 失败情形 | 处理方式 | 需求 |
|---|---|---|
| `npm update js-yaml` 解析出的版本不是 4.3.1+ | 停止。先断言 lockfile 里解析出的版本再继续；不要把 `npm` 的退出码当成证据。 | FR-1 |
| `npm update` 改动的不止预期的三行 | 停下并读 diff。额外的变动意味着 npm 解析到了目标之外；安全补丁不能夹带未经评审的解析变更。 | FR-3 |
| 出现了嵌套的 `node_modules/**/js-yaml` | 停下并加一条 `package.json` 的 `overrides` 条目，就像 #551/PR #552 不得不做的那样。断言节点**数量**是 1，而不只是顶层那个被打过补丁。 | FR-1、C-1 |
| `npm ci` 或 `npm run build` 在打好补丁的 lockfile 上失败 | 停下，不要进入 CI。按 P-17，PR 的文档站闸门会抓到它，但本地检查更便宜。 | FR-5 |
| 升级之后无限制扫描仍然报出发现 | 不要为了让它通过而收窄严重级别。任何严重级别的发现都会让真正的闸门失败（P-8）；上报它，并按本 issue 范围内的内容处理。 | FR-4 |
| 某个验证步骤改动了 `uv.lock` | 从源头防止：包装脚本的 export 传 `--frozen`（C-5）。如果是*另一个*命令弄脏了它，`git checkout -- uv.lock`，而且永远不要把它 staged。 | NFR-3、C-5 |
| 新增的表格步骤自己让 job 失败 | `exit-code: '0'` 可以避免。如果它还是出错了，`if: failure()` 意味着 job 本来就是红的 —— 闸门的结论没有变。 | FR-8 |
| 合并之后告警 #201 没有自动关闭 | 这是预期的延迟而不是失败：该告警会在下一次针对 `main` 的 Trivy 运行时关闭。通过 code-scanning API 确认，不要靠猜。 | FR-4 |

## 决策与取舍

| # | 决策 | 备选方案 | 原因 |
|---|---|---|---|
| DR-1 | 只升 lockfile，用 `npm update js-yaml`，不改 `package.json`。 | 像 #551/PR #552 为 `fast-uri` 做的那样，在 `docusaurus/package.json` 已有的 `overrides` 块里加 `"js-yaml": "^4.3.1"`。**公允地说：这是仓库里针对完全相同情形的最近先例，它能持久地把下限钉住，使得将来一次 `npm install` 也不可能退化到 4.3.1 以下，而且这个块里已经带了五条这样的条目 —— 单从一致性出发就是个站得住的理由。** | 我把两种都构建出来并 diff 了结果：**lockfile 逐字节相同**（各改 8 行）。这里 override 什么也没带来，因为只有单一提升的节点（P-12），而这恰恰是 #551 里 bun 的情况*不*成立的地方 —— 在那里 override 是承重的。一个不改变任何解析结果的条目，是一份永久性的声明，日后总得有人重新评估（「这个还需要吗？」），而对象是文档站根本不 import 的包。不加它的代价（FR-2）是有界的：文档构建是一个 PR 闸门（P-17），Trivy 是一个合并闸门，所以退化到 4.3.1 以下会被抓到两次才可能进 `main`。 |
| DR-2 | 新增第二个 `if: failure()` 的 table 格式 Trivy 步骤。 | 在失败步骤里回显 `trivy-results.sarif`（或用 `jq` 处理）—— 更便宜，不用第二次扫描。 | 复用 SARIF 意味着要在 shell 里解析 SARIF 才能得到一行可读内容，而原始文件是几千行 JSON，这并不是「日志报出失败的东西」。第二次 Trivy 运行会命中热缓存（NFR-2），而且代价**只落在失败的运行上**。考虑过并否决：给*现有*步骤加 `format: 'table'` —— 那会摧毁 Security 页所依赖的 SARIF 上传，违反 FR-9 和 `ci.yml:779` 那条承重的 `if: always()` 注释。 |
| DR-3 | 在本 issue 里修 `scripts/security-scan.sh` 和 `SECURITY.md`，尽管 #568 没有要求。 | 放着不管，另开一个后续 issue。 | 错误的命令正是 issue 自己的复现章节出错的原因，而 PR #552 的 commit message 显示这个陷阱已经被踩过一次却从未写下来。放着不管意味着第三次重新发现。代价是两个文件、几行文档的改动，和一行 lockfile 升级一起评审 —— 而且正是它让 `tasks.md` 里的验收标准可被贡献者执行。 |
| DR-4 | 留在 4.x 线（4.3.1）。 | 把 `docusaurus` 升到 `js-yaml@5.2.3`（`latest`）。 | 每个依赖方声明的都是 `^4.1.0`（P-13）；5.x 一个都不满足，所以需要跨五个包做强制 `overrides`，而那些包的 YAML 行为届时就完全未经测试。4.3.1 的 diff 是一个函数里的 4 行，可观测语义完全相同（P-3、P-7）。对一个构建期的传递依赖来说，5.x 是更大且不必要的爆炸半径。 |
| DR-5 | 不设置 `limit-severities-for-sarif: true` 来让闸门遵守 `CRITICAL,HIGH`。 | 设置它；那样 workflow 就名副其实，也与文档一致了。 | 那会**收窄一个安全闸门** —— MEDIUM 发现不再让 CI 失败 —— 这是维护者的策略决定，不该由一个安全补丁顺手做掉。它还会缩小上传到 Security 页的 SARIF，丢掉 MEDIUM/LOW 的历史。改为把文档修正得与代码一致（DR-3）。记为 OQ-1，好让维护者有意识地走另一条分支。 |
| DR-6 | 断言 `js-yaml` 节点的**数量**，而不只是顶层版本。 | `grep '"js-yaml"' package-lock.json \| grep 4.3.1` —— 更简单。 | 一份针对打过补丁的版本的 grep 会通过，而文件别处还坐着*嵌套*的有漏洞副本。这就是 #551 的失败模式，一模一样。数量断言是唯一能因为正确理由而失败的检查。 |
| DR-7 | 在 `TRIVY_SEVERITY` 未设置且不带 `--scanners` 的条件下验证。 | 使用 issue 文档里的命令。 | C-2、C-4。文档里的命令在两个彼此独立的维度上都严格弱于闸门。取舍是：无限制的命令更吵，可能会冒出与本 issue 无关的既有 MEDIUM —— 实测不会（P-9：全仓库、全严重级别，恰好一条发现）。 |

## 测试策略

这里没有应用代码，所以「测试」就是对产物的可执行断言。按团队同提交规则，它们随改动
一起交付。每一条都标注了它证明的需求。

### `docusaurus/package-lock.json` —— 任务 1 中运行的断言

| # | 用例 | 证明 |
|---|---|---|
| 1 | `lock.packages` 中恰好**一个**键匹配 `js-yaml`，且其 `version` 是 `4.3.1`。 | FR-1、C-1、DR-6 |
| 2 | 该条目的 `resolved` 以 `js-yaml-4.3.1.tgz` 结尾，`integrity` 是 `sha512-CY6crGq313MX8GkwvB7tzgp99vjQxY1++5y10/BKN/GUfHqWaOGQMNZkBvqSzsZKWk/ijwHlWzzkLulsGHhjWQ==`。 | FR-1 |
| 3 | `git diff --numstat docusaurus/package-lock.json` = `3  3`（三行改动，没有条目的新增或删除）。 | FR-3 |
| 4 | `git diff --name-only` 列出的**只有** `docusaurus/package-lock.json`。 | FR-2、FR-3 |
| 5 | `lock.packages[""].dependencies` 和 `.devDependencies` 与 `HEAD` 相比没有变化。 | FR-2 |
| 6 | 五个依赖方仍然都声明 `^4.1.0` —— 即没有任何依赖方的约束被改写。 | FR-2、NFR-1 |

### `.github/workflows/ci.yml` —— 任务 2 中运行的断言

| # | 用例 | 证明 |
|---|---|---|
| 7 | `security` job 里恰好有两个 `aquasecurity/trivy-action` 步骤，都锁定在 `57a97c7e…`。 | FR-8 |
| 8 | 新步骤有 `if: failure()`、`format: 'table'`、`exit-code: '0'`，且**没有** `severity:` 键。 | FR-8、C-2 |
| 9 | 原有的那个步骤未被修改 —— 仍是 `format: 'sarif'`、`exit-code: '1'`、`output: trivy-results.sarif`。 | FR-9 |
| 10 | `upload-sarif` 步骤保留 `if: always()`。 | FR-9 |
| 11 | 该文件能解析为 YAML，且 `security` job 的步骤顺序是扫描 → 表格 → 上传。 | FR-8、FR-9 |

### `scripts/security-scan.sh` + `SECURITY.md` —— 任务 3 中运行的断言

| # | 用例 | 证明 |
|---|---|---|
| 12 | `scripts/security-scan.sh` 不再传 `--severity`，也不再传 `--scanners`。 | FR-6、C-3、C-4 |
| 13 | 它回显的描述不再声称 `CRITICAL,HIGH`，并说明 CI 闸门在所有严重级别上都会触发。 | FR-6 |
| 14 | `scripts/security-scan.sh trivy` 在有发现时仍以非零退出，在干净树上以零退出（保留 `--exit-code 1`）。 | FR-6 |
| 15 | `scripts/security-scan.sh trivy` 之后 `git status --porcelain` 为空 —— 特别是 `uv.lock` 没有被留下修改状态。 | NFR-3、C-5 |
| 16 | `SECURITY.md` 的本地扫描代码块和 `DEVELOPMENT.md:259` 不再声明比闸门更窄的严重级别。 | FR-6 |
| 17 | `bash -n scripts/security-scan.sh` 通过。 | FR-6 |

### 最可能发生的三个缺陷及其覆盖情况

1. **嵌套的有漏洞 `js-yaml` 在升级后残留** —— #551 的失败模式，也是版本 grep 看不见的
   那个。由用例 1 覆盖（查数量，而不是查存在）。
2. **验证在 `CRITICAL,HIGH` 下通过，而真正的闸门还是红的** —— PR #552 踩到并且从未
   记录下来的陷阱。由用例 8 和 12 覆盖（新 CI 步骤和包装脚本里都没有严重级别过滤），
   以及任务 1 的无限制扫描覆盖。
3. **`uv.lock` 被扫进提交** —— 贡献者跑了仓库自己的安全包装脚本，然后
   `git add -A`。由用例 15 覆盖，以及由任务 3 让包装脚本留下干净的工作树来覆盖。

### 必须通过的命令

```bash
# Task 1
cd docusaurus && npm ci && npm run typecheck && npm run build
TRIVY_IGNORE_UNFIXED=true TRIVY_PKG_TYPES=os,library trivy fs .   # → 0 findings

# Task 2
python3 -c "import yaml,sys; yaml.safe_load(open('.github/workflows/ci.yml'))"

# Task 3
bash -n scripts/security-scan.sh && scripts/security-scan.sh trivy
git status --porcelain      # → empty
```

## 手工验证

自动化无法确认告警会关闭，因为那发生在 GitHub 侧合并之后。

1. 改动之前，抓取基线：
   `gh api "repos/musey168/museloop/code-scanning/alerts?state=open"`
   → 预期恰好是告警 #201。
2. 修复之后，在本地跑闸门的真实条件：
   `TRIVY_IGNORE_UNFIXED=true TRIVY_PKG_TYPES=os,library trivy fs .` → 0 条
   发现。**不要**换成 issue 里的 `--severity CRITICAL,HIGH` 命令（C-2）。
3. 确认工作树除预期的文件外是干净的 —— 特别是 `uv.lock` 没被碰过（C-5）。
4. 在 PR 上确认 `Security Scan` 是绿的，**并且** `Docs site` workflow 确实跑过了
   （它由 `docusaurus/**` 路径触发，所以这个改动会触发它）并且通过。
5. 刻意用红色跑一次日志可见性的改动：在一个 scratch 分支上临时还原 lockfile 那一行，
   推送，然后确认失败的 `Security Scan` job 日志现在会打印一张表，写出 `js-yaml`、
   `4.3.0`、`HIGH`、`GHSA-5p4m-2wfm-xmqj`。这是证明 FR-8 的唯一办法 —— 绿色运行
   从不执行那个 `if: failure()` 步骤。之后丢弃这个 scratch 分支。
6. 合并进 `main` 之后，重新查询告警接口，确认 #201 是 `closed`/`fixed`，并且未关闭
   告警的数量是 0。

## 开放问题

| # | 问题 | 阻塞什么 | 倾向 |
|---|---|---|---|
| OQ-1 | 是否应该通过 `limit-severities-for-sarif: true` 把闸门收窄到 `CRITICAL,HIGH`，让 workflow 与它的 `severity:` 输入名副其实？ | 本 issue 里没有任何东西 —— 文档修复（DR-5）已经把不一致消解到了安全的方向。阻塞的是将来任何「把 MEDIUM 当作不阻塞」的决定。 | **不。** 目前的闸门比文档更严；让文档诚实起来不花任何代价，而收窄闸门会丢掉 MEDIUM/LOW 的 SARIF 历史，并且是一项策略变更。如果维护者确实想要，它应该是单独的 PR，并在那里说明理由。 |
| OQ-2 | 为什么在安全更新已启用且未暂停的情况下，Dependabot 没有提 PR，而且对一个被 Trivy 评为 HIGH 的包它报告 **0** 条未关闭告警（P-22）？ | 这里没有（FR-7 手动落地了修复）。阻塞的是依赖 Dependabot 来处理*下一个*同类通告。 | 最可能是因为该通告对 Dependabot 的告警流水线来说还太新，或者 `docusaurus/` 不在某个 Dependabot ecosystem 配置里 —— 这个仓库里**没有 `.github/dependabot.yml`**（已验证：本地不存在，contents API 返回 404），但 dependabot 此前朝 `/docusaurus` 开过 PR（#549、#550），所以这个生态是以别的方式被发现的。值得开一个后续 issue；一个悄悄比人们以为的覆盖更少的扫描器，比这次升级本身更费钱。 |
| OQ-3 | 是否应该让 `uv export` 不再改动 `uv.lock`（C-5）—— 比如用 `--frozen`，或在包装脚本的 trap 里还原文件？ | 没有。**本地包装脚本已在实现期间解决。** | **对 `scripts/security-scan.sh` 已完成：** export 现在传 `--frozen`。实测：输出完全相同（1837 行），而普通 export 会留下 ` M uv.lock`，现在 `git status` 保持干净。这是必需的，不是可选的 —— 否则 T3 的验收标准「跑完包装脚本后工作树干净」无法达到，而把手动 `git checkout -- uv.lock` 写成补救办法，等于让陷阱继续武装着等那个忘记它的人。**对 `ci.yml:752` 仍然开放**，那里有同样的调用；在那里无害（临时检出），所以它不在本 PR 的范围内。 |
| OQ-4 | 文档站是否还是应该在 `overrides` 里钉住 `js-yaml`，作为对未来退化的下限（DR-1 的备选）？ | 没有。 | **不**，按 DR-1 —— 它今天不改变任何字节，还多出一条需要日后重新评估的永久条目。等 npm 哪天非确定性地解析这个节点，或者树里出现第二个 `js-yaml` 节点时再重新考虑。 |
