# 需求：把 `js-yaml` 的 GHSA-5p4m-2wfm-xmqj 从 `docusaurus/package-lock.json` 中清除

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#568](https://github.com/musey168/museloop/issues/568)
**范围：** `security-patch` —— 只改 lockfile 的依赖升版，外加一处 CI 可观测性改动。
**状态：** 已定规格，尚未实现。

---

## 背景

Trivy 代码扫描告警 **#201** 把 `docusaurus/package-lock.json:11016` 中的 `js-yaml@4.3.0` 标记为易受 **GHSA-5p4m-2wfm-xmqj** 影响（HIGH，CVSS 7.5，CWE-407）。它是仓库中**唯一**未关闭的代码扫描告警，而 `Security Scan` 也是 `main` 上唯一失败的作业。

仓库里没有任何改动引发此事。该公告于 2026-08-06T20:27:32Z 发布，针对的是未变的锁定版本；告警于 2026-08-07T04:24:47Z 创建。此后 `main` 的 CI 首次运行就变红了。

**有人必须牢牢记住的那一条硬约束：**`Security Scan` 这道闸门**不是**按 `CRITICAL,HIGH` 运行的。只要 `format` 为 `sarif` 且 `limit-severities-for-sarif` 不是 `true`，`trivy-action` 的 `entrypoint.sh:76-83` 就会执行 `unset TRIVY_SEVERITY` —— `.github/workflows/ci.yml:763-772` 正是这种情况。因此该作业在任何严重级别上失败都会挂，包含 LOW 和 UNKNOWN。若按 `SECURITY.md:102` 和 `scripts/security-scan.sh:31-35` 的说法用 `--severity CRITICAL,HIGH` 来验证修复，检查的条件**比闸门更窄**，可能报出假的「全部通过」。本规格中的每一项验收检查都按闸门真实的、不受限的严重级别运行。

## 依赖状态

| 依赖 | 提供什么 | 已核实状态 |
|---|---|---|
| `js-yaml@4.3.1` | 修补后的 `resolveYamlOmap`（O(n) 键集合） | **已在 npm 发布。** `npm view js-yaml versions` 列出了 `4.3.1`；`dist-tags.v4-legacy = 4.3.1`。tarball 已下载并阅读。 |
| GHSA-5p4m-2wfm-xmqj | 本次要清除的公告 | **未关闭，已复核。** `gh api advisories/GHSA-5p4m-2wfm-xmqj`：严重级别 `high`，CVSS 7.5，未分配 CVE，修复区间 `>=4.0.0 <4.3.1` → `4.3.1` 与 `>=3.0.0 <3.15.1` → `3.15.1`。 |
| 代码扫描告警 #201 | 阻塞 CI 的信号 | **未关闭。** 唯一的未关闭告警；`gh api .../code-scanning/alerts?state=open` 恰好返回 1 条。 |
| Dependabot | 本会自动修复 | **已启用但并未提交 PR。** `dependabot_security_updates: enabled`，`automated-security-fixes: {enabled: true, paused: false}`，然而 `dependabot/alerts?state=open` 返回 **0**，也不存在 js-yaml 的 PR。需要人工修复；见 FR-7。 |
| `#551` / PR #552 | 同类形态的先例 | **已合并**（`dd32f15`）。形态相同，但它的 `bun update` 步骤**不够**，还需要在 `package.json` 里加一条 `overrides` —— 本规格为 npm 场景解决了这个差异（见 DR-1）。 |
| 文档站点构建 | 必须扛得住这次升版 | **在 4.3.1 上为绿。** `npm ci && npm run typecheck && npm run build` 在打过补丁的 lockfile 上本地全部通过。 |

## 证据来源

本规格依赖的每一条论断各占一行。

| # | 论断 | 标签 | 证据 |
|---|---|---|---|
| P-1 | 有漏洞的代码是 `resolveYamlOmap` 里逐元素循环中的 `objectKeys.indexOf(pairKey)`，导致解析复杂度为 O(n²)。 | **已观测** | 阅读从 `js-yaml-4.3.0.tgz` 解包出的 `lib/type/omap.js:11-31`。 |
| P-2 | 4.3.1 用对象加 `_hasOwnProperty.call` + `Object.defineProperty` 取代数组，从而修复该问题。 | **已观测** | `diff -u p430/lib/type/omap.js p431/lib/type/omap.js` —— 4 行改动。 |
| P-3 | 4.3.1 **没有改动任何其他东西**。 | **已观测** | 对两个 tarball 做 `diff -rq`：只有 `lib/type/omap.js`、6 个 `dist/` 构建产物以及 `package.json` 的 `version` 字段不同。没有 API、依赖或引擎版本变化。 |
| P-4 | 二次方路径需要**显式 `!!omap` 标签**；未加标签的 YAML 不受影响。 | **已观测** | `omap` 在 `lib/schema/default.js` 的 `explicit:` 列表里，不在 `implicit:` 里。实测：32 000 条带标签记录 = 655.9 ms；同样 32 000 条**不带标签** = 49.2 ms（没有二次方项）。 |
| P-5 | 增长是二次方的，且在现实规模下代价明显。 | **已观测（实测）** | 4.3.0 上 `yaml.load` 一个 `!!omap`：n=4 000 → 17.7 ms；8 000 → 50.9 ms；16 000 → 172.1 ms；32 000 → 655.9 ms（每翻倍约 3.8×）。同样输入在 4.3.1 上：8.6 / 16.6 / 26.5 / 74.0 ms。一份 490 KB 的文档在单核上要花 656 ms。 |
| P-6 | 映射键下嵌套的 `!!omap` 同样会触发 —— 标签不必在文档根上。 | **已观测（实测）** | `title: x\nitems: !!omap\n  - …` × 32 000 → 4.3.0 上 631.0 ms。这正是通过 markdown frontmatter 能碰到的形态。 |
| P-7 | 升版前后 `!!omap` 语义逐字节一致，包括原型污染类键名。 | **已观测** | 6 个用例（`valid`、`dup`、`__proto__`、`__proto__` 重复、`hasOwnProperty`、`toString` 重复）在 4.3.0 与 4.3.1 上结果完全相同：值相同，抛错相同。正是 `Object.defineProperty` 这种写法让 `__proto__` 不被吞掉。 |
| P-8 | `Security Scan` 闸门按**所有**严重级别运行，不是 `CRITICAL,HIGH`。 | **已观测** | 锁定 SHA `57a97c7e`（即标签 `v0.35.0`）下的 `entrypoint.sh:76-83` 会 `unset TRIVY_SEVERITY`。在运行 31177773018 的实时日志中确认：`Building SARIF report with all severities` / `Running Trivy with options: trivy fs .`。 |
| P-9 | 在不限制严重级别的情况下，`js-yaml` 是仓库**唯一**的发现项 —— 任何严重级别都算。 | **已观测（实测）** | `TRIVY_IGNORE_UNFIXED=true TRIVY_PKG_TYPES=os,library trivy fs .`（不设 severity，trivy 0.69.0，DB 2026-08-07）→ `{'HIGH': 1}`，MEDIUM/LOW/UNKNOWN 均为零，密钥、配置错误均为零。 |
| P-10 | 只升 `js-yaml` 就能让扫描干净。 | **已观测（实测）** | 对打过补丁的 lockfile 跑同样的无限制扫描 → **0 findings**。 |
| P-11 | `npm update js-yaml` 产生的是最小且正确的 lockfile 改动，**不会**新增直接依赖。 | **已观测（实测）** | 实际执行过（带与不带 `--package-lock-only` 都试）。差异恰好 8 行：`node_modules/js-yaml` 下的 `version`、`resolved`、`integrity`。`package.json` 逐字节一致；`packages[""].dependencies` 未变。 |
| P-12 | 依赖树中恰好只有**一个** `js-yaml` 节点 —— 没有嵌套副本会漏掉。 | **已观测** | 枚举 `Object.keys(lock.packages)`：唯一命中是 `node_modules/js-yaml`。这正是 npm 的扁平提升够用、而 bun 在 #551 里不够用的原因。 |
| P-13 | 全部五个依赖方都声明 `^4.1.0`，该范围已包含 4.3.1。 | **已观测** | 走查 lockfile 中每个 `dependencies`/`devDependencies`/`peerDependencies` 块：`@11ty/gray-matter`、`@docusaurus/plugin-content-docs`、`@docusaurus/utils`、`@docusaurus/utils-validation`、`cosmiconfig` —— 全是 `^4.1.0`，且都在 `dependencies` 下。 |
| P-14 | 文档站点在 4.3.1 上能构建、能通过类型检查。 | **已观测（实测）** | `npm ci` → `npm run typecheck`（退出码 0）→ `npm run build` → `[SUCCESS] Generated static files`。确认安装树为 `4.3.1`。 |
| P-15 | 失败作业的日志不给出任何发现项，因此这次失败看起来像幽灵。 | **已观测** | 运行 31177773018 中 `Security Scan` 作业的完整日志：SARIF 输出到 `trivy-results.sarif`；日志在扫描器提示之后就结束了，没有发现项表格。 |
| P-16 | `Security Scan` 是 `main` 上唯一失败的作业。 | **已观测** | 运行 31177773018（`e592b21`，当前 `main` 及本分支 HEAD）：13 成功、1 失败（`Security Scan`）、1 跳过（`Dependency Review`）。 |
| P-17 | 文档站点构建在 PR 上有闸门，因此 lockfile 回归会在合并前被拦下。 | **已观测** | `.github/workflows/gh-pages.yml:10-18` 在 `pull_request` 且 `paths: docusaurus/**` 时触发；`build` 作业执行 `npm ci`、`typecheck`、`build`。部署则由 `github.event_name == 'push'` 把关。 |
| P-18 | `uv export` —— CI 与本地封装脚本都会跑 —— **会改动**被跟踪的 `uv.lock`。 | **已观测（实测）** | 用 uv 0.9.4 跑过两次 `uv export --format requirements-txt`；每次 `git status` 都显示 ` M uv.lock`（16 行增 / 16 行删：`museloop` 版本从 2.4.1 回退到 2.4.0，外加标记位变动）。两次都已还原。 |
| P-19 | 这里实际被 `js-yaml` 解析的 YAML 是仓库自己写的 frontmatter 与配置。 | *源码阅读推断* | 阅读调用点：`@11ty/gray-matter/lib/engines.js:15`（`parse: yaml.load.bind(yaml)`），由 `@docusaurus/utils/lib/markdownUtils.js:18` 进入；`cosmiconfig/dist/loaders.js:47-50`；`@docusaurus/utils/lib/dataFileUtils.js:18`；`@docusaurus/utils-validation/lib/{tagsFile,validationUtils}.js`；`@docusaurus/plugin-content-docs/lib/sidebars/index.js:19`。全部发生在构建期。推断：没有不可信输入能到达它们，因为站点是用本仓库自己的代码树构建的。 |
| P-20 | 仓库里今天没有任何文件包含 `!!omap` 标签。 | **已观测** | `grep -rn '!!omap' .`（排除 `node_modules`）→ 零命中。所以二次方路径目前完全没有被触发。 |
| P-21 | 该公告是 CVE-2026-59870 / GHSA-724g-mxrg-4qvm 的非回溯版本。 | **已观测** | `gh api advisories/GHSA-724g-mxrg-4qvm`：CVE-2026-59870，**medium**，区间 `>=5.0.0 <=5.2.0` → 修复于 `5.2.1`。注意严重级别与本公告的 `high` 不同。 |
| P-22 | 即便 Dependabot 已启用，也没有为这个依赖开 PR。 | **已观测** | 设置显示已启用且未暂停；`dependabot/alerts?state=open` 返回 0，而 Trivy 报告了该发现。两个扫描器结论不一致。 |

**本设计依赖 P-8、P-10、P-11、P-12 和 P-14。** P-8 划定了验收线（搞错了就会本地检查通过、闸门照样变红）。P-10 说明只升这一个包就足够。P-11 与 P-12 合起来解释了为什么这里不需要改 `package.json`，尽管 #551 需要。P-14 说明这次升版对唯一重要的消费者是安全的。

## 功能需求

### FR-1 —— 把 `js-yaml` 解析到已修补的版本

`docusaurus/package-lock.json` 中的 lockfile **必须**把 `node_modules/js-yaml` 解析到 4.x 线内的 `4.3.1` 或更高版本，并且 `resolved` URL 与 `integrity` 哈希相匹配。

*理由：*4.3.1 是 4.x 中第一个带 O(n) `resolveYamlOmap` 的版本（P-2），而按 P-3 它没有其他改动，所以这是刚好够用的最小动作。留在 4.x 而不是跳到 5.x，可以让所有 `^4.1.0` 约束（P-13）继续可满足，一个依赖方都不用动。

### FR-2 —— 不要新增直接依赖

`docusaurus/package.json` 的 `dependencies` 与 `devDependencies` 在改动前后**必须**逐字节一致。

*理由：*`js-yaml` 只作为传递依赖存在（P-13）。把一个构建期传递依赖提升为文档站点的显式依赖，会让仓库对一个自己并未 import 的包负责，而且会在公告不再重要之后长期存在。#551 正好踩了这个坑：`bun update`「新增了一个直接依赖」（PR #552 自己的提交信息）。

### FR-3 —— 修复提交中除 lockfile 外不改任何文件

依赖修复改动**必须**只触碰一个文件：`docusaurus/package-lock.json`，且其中只触碰 P-11 指出的那三行。

*理由：*按 P-11 与 P-12，最小编辑也就是完整编辑。任何额外的 lockfile 变动都说明 `npm` 解析出了目标之外的东西，在安全补丁里合入前需要先复核。

### FR-4 —— 按闸门真实的严重级别清除告警

改动后，以 `TRIVY_IGNORE_UNFIXED=true`、`TRIVY_PKG_TYPES=os,library` 运行且**不设置 `TRIVY_SEVERITY`** 的 `trivy fs .` **必须**报告零漏洞。

*理由：*这正是 `Security Scan` 判定的条件（P-8），而不是仓库文档里写的 `CRITICAL,HIGH` 条件。P-9 确立了基线在任何严重级别上本就是干净的，所以这条需求当前可满足 —— 但仅仅因为没有别的未决项。**本条需求刻意与 `SECURITY.md:102` 和 `scripts/security-scan.sh:31-35` 矛盾；FR-6 负责把二者对齐。**

### FR-5 —— 保持文档站点能构建

在 `docusaurus/` 下，`npm ci`、`npm run typecheck` 与 `npm run build` **必须**在打过补丁的 lockfile 上全部成功。

*理由：*文档站点是这个 lockfile 唯一的消费者，而按 P-17 它的构建是 PR 闸门 —— 因此回归会挡住合并，而不是流到 `main`。P-14 记录了它当前已通过。

### FR-6 —— 让文档里写的本地扫描与真实闸门一致

`scripts/security-scan.sh` 与 `SECURITY.md` 的「Running Security Scans Locally」小节**必须**描述一种调用方式，其通过/失败条件不窄于 CI 闸门的条件。

*理由：*今天两处都要求用 `--severity CRITICAL,HIGH`，按 P-8 这严格窄于 CI 实际强制的条件。一个照文档行事、看到绿灯就推送的贡献者，仍可能因为一个 MEDIUM 发现项把 `main` 弄红。文档对自己所描述的工具描述有误；这是一个独立于本公告的缺陷。**这是本规格中唯一一条 issue 本身没有要求的需求。**

### FR-7 —— 人工落地修复，而不是等 Dependabot

该修复**必须**由本次改动提交，**不得**推迟给自动化依赖 PR。

*理由：*Dependabot 安全更新已启用且未暂停，但按 P-22，它对一个被 Trivy 判为 HIGH 的包报告 **0** 条未关闭告警 —— GitHub 的公告库里有这条公告（`gh api advisories/…` 能答出来），但 Dependabot 没有针对这个 lockfile 提出它。等一个从未触发的机器人，会让 `main` 一直红着。

### FR-8 —— 在作业日志里露出发现项

`Security Scan` 作业**必须**把导致它失败的任何发现项的身份信息打印到该作业自己的日志里 —— 至少包括包名、已安装版本、严重级别和公告 ID。

*理由：*按 P-15，`format: 'sarif'` 把发现项送进文件，因此让构建失败的作业什么也没点名。当前日志只显示扫描器启动、若干提示，然后是非零退出。要查清 #568，需要额外发起一次对代码扫描端点的 `gh api` 调用，才知道这次失败到底是什么。覆盖 issue 中「值得单独考虑」那段话，本规格把它提为范围内：它正是这个 issue 需要人工调查才能开起来的原因。*对应 AC-6。*

### FR-9 —— 保留 SARIF 上传

SARIF 报告**必须**在成功和失败的运行中都继续生成并上传到 Security 标签页。

*理由：*`ci.yml:779` 处的 `if: always()` 及其注释是关键 —— 没有它，发现项会让扫描步骤失败并跳过上传，从而把导致构建失败的那个发现项本身藏起来。FR-8 不得以挤掉 SARIF 输出的方式实现；因此设计上采用两步走（DR-2）。

## 非功能需求

### NFR-1 —— 文档构建不引入新的网络或构建期开销

本次改动**不得**增加 `docusaurus/` 的已安装依赖数量。

*理由：*对一个既有单一节点的升版（P-12），且不涉及依赖变化（P-3），不会改变依赖图中的任何边。

### NFR-2 —— 新增的 Trivy 步骤**不得**让作业多花超过一次扫描的时间

为 FR-8 增加的任何步骤**必须**复用已经填充好的 Trivy 缓存，而不是重新下载漏洞库。

*理由：*漏洞库下载为 103.74 MiB，在运行 31177773018 中占了这个作业 28 s 里的 3.7 s。`TRIVY_CACHE_DIR` 由该 action 在每次调用时设置（`action.yaml:248`），所以同一作业里的第二个步骤会命中温缓存。

### NFR-3 —— 不要改动 `uv.lock`

本次改动中任何验证步骤之后，工作树**不得**包含对 `uv.lock` 的修改。

*理由：*P-18 —— CI 的扫描作业与 `scripts/security-scan.sh` 都会跑的 `uv export` 会顺带重写被跟踪的 `uv.lock`（它把包版本从 2.4.1 回退到 2.4.0）。任何在本地复现这个修复的人都会发现一个与修复本身无关的脏 `uv.lock`，而且很容易把它一起提交进安全补丁。本规格验证期间遇到并还原了两次。封装脚本的做法是给它的 `uv export` 传 `--frozen`（C-5），从根上消除该副作用，而不是文档化一个清理步骤；`ci.yml:752` 保留普通调用，那里用临时检出目录，无害（OQ-3）。

## 验收标准 → 需求映射

issue 是用散文而非编号列表陈述其修复点的。它的检查项在此列为 AC-1…AC-6 并做映射。

| AC | 来自 issue | 覆盖它的需求 |
|---|---|---|
| AC-1 | 「验证 `docusaurus/package-lock.json` 解析到 `js-yaml@4.3.1`」 | FR-1 |
| AC-2 | 「不需要改 `package.json`」 | FR-2、FR-3 |
| AC-3 | 「确认文档站点仍能构建（`npm run build`）」 | FR-5 |
| AC-4 | 「提交 lockfile」 | FR-3、FR-7 |
| AC-5 | 「确认告警 #201 在下次 Trivy 扫描时自动关闭」 | FR-4 |
| AC-6 | 「值得单独考虑：加上 `format: 'table'` …… 让作业日志能说出它失败在哪」 | FR-8、FR-9 |

AC-6 是 issue 唯一搁置的一项。它被拉进范围内：这是同一族文件里五行的流程改动，而按 P-15，它正是这个告警需要人工调查才找得出来的原因。

## issue 内部的矛盾及其解决

issue 的「Reproducing locally」一节规定使用
`trivy fs --scanners vuln --severity CRITICAL,HIGH --ignore-unfixed docusaurus/`。
该命令确实能复现**这个**发现项（已验证 —— 它会打印 js-yaml 那一行）。但按 P-8，它**不能**复现**这道闸门**：CI 会丢弃严重级别过滤，而 issue 自己的「Summary」一节又对闸门下了结论（「CI 中唯一失败的作业」）。用这条窄命令确认修复，等于检查了一个比必须成立的条件更弱的条件。

| 方案 | 结论 |
|---|---|
| 按 issue 与 `SECURITY.md` 的说法在 `CRITICAL,HIGH` 上验证 | **否决。** 比闸门更窄（P-8）。在 MEDIUM 发现项让 `main` 持续变红时它依然通过。这正是 PR #552 提交信息里记载踩过的坑。 |
| 不设严重级别、与闸门一致地验证 | **采纳**（FR-4）。P-9 表明无限制的基线只有一个 HIGH，因此实际中这不是更大的网，而是同一张网被正确描述了。 |
| 改 `ci.yml` 让它传 `limit-severities-for-sarif: true`，使闸门遵守 `CRITICAL,HIGH` | **此处否决。** 这会让闸门与文档一致，但同时收窄了一道已存在的安全闸门 —— 属于策略变更而非补丁。它还会缩小上传到 Security 标签页的 SARIF 内容。超出范围；记为 OQ-1。 |

这个矛盾的另一半 —— 仓库文档误述了自己的闸门 —— 由 FR-6 修正，而不是留着不管。
