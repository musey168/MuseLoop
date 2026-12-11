# 任务：清除 GHSA-5p4m-2wfm-xmqj 并让 Security Scan 记录它发现的问题

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#568](https://github.com/musey168/museloop/issues/568)
**需求：** [requirements.md](requirements.md) · **设计：** [design.md](design.md)

---

## 并行化方案

三个任务，没有共享文件，因此三个都可以在同一波次里跑。

| 波次 | 任务 | 独占拥有 | 依赖 |
|---|---|---|---|
| 1 | **T1**——把 `js-yaml` 升到 4.3.1 | `docusaurus/package-lock.json` | — |
| 1 | **T2**——让扫描任务记录它发现的问题 | `.github/workflows/ci.yml` | — |
| 1 | **T3**——修正文档里写的扫描条件 | `scripts/security-scan.sh`、`SECURITY.md`、`DEVELOPMENT.md` | — |

没有任何两个任务拥有同一个文件。T1 是修复；T2 与 T3 是可观测性与文档修正，
让下一次同类问题不至于又花掉一次人工排查。

**一个跨任务隐患：** T1 和 T3 都会*运行* Trivy 做验证，而 T3 的验证会运行包装脚本的
`uv export`，这会改动被版本管理的 `uv.lock`（C-5、P-18）。T3 从源头消除了这一隐患：
加上 `--frozen`；在那处改动落地之前，任何运行该包装脚本的人都必须执行
`git checkout -- uv.lock`，并且任何时候都不该 `git add -A`。T1 的验证不会调用
`uv export`，不受影响。

---

## T1——在文档 lockfile 中把 `js-yaml` 升到 4.3.1

**状态：** [x] 已完成——已实现并验证
**拥有：** `docusaurus/package-lock.json`

### 说明

执行 `cd docusaurus && npm update js-yaml`。预期是 8 行 diff：单个
`node_modules/js-yaml` 条目上的 `version`、`resolved`、`integrity`。`package.json`
必须逐字节保持不变。

**需要警惕的典型缺陷：**

1. **只检查存在性而不检查数量。** grep 到 `4.3.1` 就算通过，但 lockfile 里别处仍可能
   残留一份有漏洞的嵌套副本——这正是 #551 的失败模式：当时 `bun update` 留下了 `ajv`
   的嵌套副本，需要在 `package.json` 里加一条 `overrides` 条目（PR #552）。npm 会把五个
   `^4.1.0` 依赖全部提升到这里的同一个节点上，因此 `npm update` 就够了——但要断言
   **数量是 1**，不要想当然。
2. **在 `CRITICAL,HIGH` 上做验证。** issue 与 `SECURITY.md` 都这么说。但 `trivy-action`
   在 `format: sarif` 下会丢弃严重级别过滤（`entrypoint.sh:76-83`），所以这道闸门在
   *所有*严重级别上都会触发。验证时要让 `TRIVY_SEVERITY` 保持未设置，否则你的检查比
   闸门本身更宽松。
3. **把 npm 的退出码当作证据。** `npm update` 可能一边打印 `up to date` 一边以 0 退出，
   什么也没改。要从文件里读出实际解析到的版本。
4. **提交多余的 lockfile 变动。** 改动超过三行说明 npm 解析到了目标之外的内容；
   在把它放进安全补丁之前先停下来读 diff。

**不要**在 `docusaurus/package.json` 的 `overrides` 块里加 `js-yaml` 条目。它会产出
逐字节相同的 lockfile（DR-1），而且会是一个永久的空操作条目。

### 覆盖的需求

FR-1、FR-2、FR-3、FR-4、FR-5、FR-7、NFR-1

### 验收标准

- [x] `node -e "const l=require('./docusaurus/package-lock.json'); const k=Object.keys(l.packages).filter(x=>/(^|\/)js-yaml$/.test(x)); console.log(k.length, k.map(x=>l.packages[x].version))"` 恰好打印 `1 [ '4.3.1' ]`。
- [x] `node_modules/js-yaml` 条目的 `resolved` 以 `js-yaml-4.3.1.tgz` 结尾，其 `integrity` 为 `sha512-CY6crGq313MX8GkwvB7tzgp99vjQxY1++5y10/BKN/GUfHqWaOGQMNZkBvqSzsZKWk/ijwHlWzzkLulsGHhjWQ==`。
- [x] `git diff --numstat docusaurus/package-lock.json` 打印 `3	3	docusaurus/package-lock.json`。
- [x] `git diff --name-only` 只列出 `docusaurus/package-lock.json`，没有别的。
- [x] `git diff --quiet HEAD -- docusaurus/package.json` 以 0 退出（package.json 未被改动）。
- [x] 五个依赖方仍然都声明 `^4.1.0`：`node -e "const l=require('./docusaurus/package-lock.json'); const r=Object.entries(l.packages).filter(([,v])=>v.dependencies&&v.dependencies['js-yaml']).map(([k,v])=>[k,v.dependencies['js-yaml']]); console.log(r.length, new Set(r.map(x=>x[1])))"` 打印 `5 Set(1) { '^4.1.0' }`。
- [x] `cd docusaurus && npm ci && npm run typecheck && npm run build` 全部成功，最后是 `[SUCCESS] Generated static files`。
- [x] `node -e "console.log(require('./docusaurus/node_modules/js-yaml/package.json').version)"` 打印 `4.3.1`。
- [x] `TRIVY_IGNORE_UNFIXED=true TRIVY_PKG_TYPES=os,library trivy fs . --format json --output /tmp/t.json --quiet` 之后统计 `Results[].Vulnerabilities` 打印 **0**，且环境中 `TRIVY_SEVERITY` 处于未设置状态。
- [x] `git status --porcelain` 显示 `uv.lock` 没有被修改。

**必须通过的令：**
```bash
cd docusaurus && npm ci && npm run typecheck && npm run build
```

---

## T2——让 Security Scan 任务说清它到底败在哪

**状态：** [x] 已完成——已实现并验证
**拥有：** `.github/workflows/ci.yml`

### 说明

把 [design.md § Interfaces](design.md#接口) 中逐字给出的、带 `if: failure()` 的
table 格式 Trivy 步骤，加到 `security` 任务里，位置在既有的扫描器步骤
（`ci.yml:763-772`）与 SARIF 上传（`ci.yml:774-781`）之间。保留注释块——它记录了每个
字段为何是现在这个值。

今天 `Security Scan` 失败时只打印一个退出码、不打印任何发现，因为 `format: 'sarif'`
把输出重定向到了文件。定位 #568 需要在流程之外额外调用
`gh api .../code-scanning/alerts`。

**需要警惕的典型缺陷：**

1. **把既有步骤的 `format` 改成 `table`，而不是新增一个步骤。** 那会毁掉 Security
   标签页依赖的 SARIF 上传，而 `ci.yml:776-778` 处的 `if: always()` 注释正好说明了
   为什么那个上传是关键路径。FR-9 禁止这样做。
2. **在新步骤上写 `severity: 'CRITICAL,HIGH'`。** 那会打印出比「导致构建失败的那次」
   *更窄*的一组结果——而且可能在任务标红时**什么都不打印**，这比现在的沉默更糟，
   因为它看起来像是权威结论。完全不要写 `severity:`。
3. **漏掉 `exit-code: '0'`。** 没有它，第二个步骤也会失败，日志里就看不出哪一步才是
   闸门。
4. **用了别的 action SHA。** 两个步骤都必须固定到 `57a97c7e…`，这样仓库里只需要
   考虑一个 Trivy 版本。

### 覆盖的需求

FR-8、FR-9、NFR-2

### 验收标准

- [x] `python3 -c "import yaml; yaml.safe_load(open('.github/workflows/ci.yml'))"` 以 0 退出。
- [x] `grep -c 'aquasecurity/trivy-action@57a97c7e7821a5776cebc9bb87c984fa69cba8f1' .github/workflows/ci.yml` 打印 `2`。
- [x] `grep -c 'aquasecurity/trivy-action' .github/workflows/ci.yml` 同样打印 `2`——也就是说没有引入未固定或固定方式不同的引用。
- [x] 新步骤的块里包含 `if: failure()`、`format: 'table'` 与 `exit-code: '0'`，并且**不含**任何 `severity:` 键。
- [x] 原有的扫描器步骤仍然保持 `format: 'sarif'`、`output: 'trivy-results.sarif'`、`severity: 'CRITICAL,HIGH'`、`ignore-unfixed: true` 与 `exit-code: '1'`，未被改动。
- [x] `upload-sarif` 步骤仍然带有 `if: always()`。
- [x] 在 `security` 任务内部，步骤顺序是：扫描器（sarif）→ table → upload-sarif。通过读取解析后的 `jobs.security.steps` 名称列表核对。
- [x] 本任务的 `git diff --name-only` 只列出 `.github/workflows/ci.yml`，没有别的。

**必须通过的命令：**
```bash
python3 -c "import yaml,sys; d=yaml.safe_load(open('.github/workflows/ci.yml')); \
names=[s.get('name') for s in d['jobs']['security']['steps']]; print(names); \
sys.exit(0 if len([s for s in d['jobs']['security']['steps'] if 'trivy-action' in str(s.get('uses',''))])==2 else 1)"
```

---

## T3——修正文档里写的本地扫描条件

**状态：** [x] 已完成——已实现并验证
**拥有：** `scripts/security-scan.sh`、`SECURITY.md`、`DEVELOPMENT.md`

### 说明

`scripts/security-scan.sh:24` 回显「matching CI」，接着在 31-35 行传入
`--severity CRITICAL,HIGH`——而 CI 并不理会这个过滤。`SECURITY.md:99-104` 记录的是同一条
偏窄的命令，而且额外带了 `--scanners vuln`，这会关掉 CI *确实*在跑的密钥扫描
（任务日志里 `[vuln]` 与 `[secret]` 都会出现）。`DEVELOPMENT.md:259` 也重复写着
「(CRITICAL/HIGH)」。

改包装脚本：去掉 `--severity` 与 `--scanners`，让它自己的通过/失败条件不再比闸门的
条件更窄；同步更新它回显的描述；并修正那两处正文表述。保留 `--exit-code 1` 与
`--ignore-unfixed`。要明确地、写在读者能看到的地方说明：CI 闸门在**所有**严重级别上
都会触发，因为 `trivy-action` 在 `format: sarif` 下会清掉 `TRIVY_SEVERITY`——正是这条
事实的缺失导致了本次问题。

**需要警惕的典型缺陷：**

1. **在改标志列表时把 `--exit-code 1` 也一起删掉**，那会让包装脚本变成一个永远成功的
   报告器——一个永远不会失败的检查。
2. **留下脏的 `uv.lock`。** 脚本里的 `uv export` 会重写被版本管理的 `uv.lock`
   （把版本 2.4.1 退回 2.4.0）。它事后会清理 `requirements.txt`，但不会清理 `uv.lock`。
   要修因而不是修症：给 export 加上 `--frozen`，让它只读 lockfile 而不重写。不要满足于
   在文档里写一句 `git checkout -- uv.lock` 的补救办法，也不要在任何时候 `git add -A`。
3. **通过收窄 CI 来「修复」这个不匹配。** 设置 `limit-severities-for-sarif: true` 确实能
   让闸门与文档一致，但它会收窄一道既有的安全闸门，并丢掉 MEDIUM/LOW 的 SARIF 历史。
   作为 DR-5 / OQ-1 已被否决；不在本任务范围内。
4. **改了 `SECURITY.md` 却忘了 `DEVELOPMENT.md:259`**，让两处说法互相矛盾。

### 覆盖的需求

FR-6、NFR-3

### 验收标准

- [x] `grep -n 'severity' scripts/security-scan.sh` 在 `trivy fs` 调用上没有返回任何 `--severity` 标志。
- [x] `grep -n 'scanners' scripts/security-scan.sh` 没有任何输出。
- [x] `grep -n 'exit-code 1' scripts/security-scan.sh` 仍然能匹配到，且 `--ignore-unfixed` 被保留。
- [x] 脚本回显的横幅不再声称 `CRITICAL,HIGH`，并说明闸门在所有严重级别上运行。
- [x] `bash -n scripts/security-scan.sh` 以 0 退出。
- [x] `scripts/security-scan.sh trivy` 在当前（T1 之后的）代码树上以 0 退出，且其输出显示扫描确实执行了。
- [x] `scripts/security-scan.sh trivy` 之后紧接着 `git status --porcelain` 为**空**——特别是 `uv.lock` 没有被留下修改状态。**做法是给脚本的 `uv export` 传 `--frozen`**，而不是手工还原：普通 export 会重写被版本管理的 lockfile（P-18），而 `--frozen` 只读不写。实测：两种方式产出的 `requirements.txt` 都是同样的 1837 行。不要用 `git checkout -- uv.lock` 来「满足」这条标准——那只是把隐患留给下一个贡献者。
- [x] `SECURITY.md` 的「Running Security Scans Locally」小节不再展示比闸门更窄的 `--severity`，不再展示 `--scanners vuln`，并点名说明 `trivy-action` 清除严重级别过滤的行为。
- [x] `DEVELOPMENT.md:259` 不再把「(CRITICAL/HIGH)」写成扫描的闸门条件。
- [x] 本任务的 `git diff --name-only` 只列出 `scripts/security-scan.sh`、`SECURITY.md`、`DEVELOPMENT.md`。

**必须通过的命令：**
```bash
bash -n scripts/security-scan.sh && scripts/security-scan.sh trivy && \
  test -z "$(git status --porcelain)"
```

---

## 不在范围内

| 条目 | 归属 |
|---|---|
| 通过 `limit-severities-for-sarif: true` 把闸门收窄到 `CRITICAL,HIGH` | OQ-1——需要维护者做策略决定；它会*减少* CI 拦下的东西。 |
| 为什么 Dependabot 没有提交 PR、并且对一个 HIGH 级 Trivy 发现报告 0 个未决告警；是否应该存在 `.github/dependabot.yml`（目前没有） | OQ-2——后续 issue。扫描覆盖面小于自以为的覆盖，这比本次升级更重要。 |
| 让 `uv export` 在 **`ci.yml:752`** 不再改动 `uv.lock` | OQ-3——在一次性的 CI 检出上无害，所以不纳入本 PR。**包装脚本**那一侧已在这里用 `--frozen` 修好，因为 T3 的干净代码树标准要求这样做。 |
| 在 `docusaurus/package.json` 的 `overrides` 里固定 `js-yaml` 作为回归下限 | OQ-4 / DR-1——今天产出的 lockfile 逐字节相同，所以这是个空操作条目。 |
| 把 `docusaurus` 升级到 `js-yaml@5.x` | DR-4——不满足五条 `^4.1.0` 约束中的任何一条。 |
| 对已发布的 `museloop` 包的任何改动 | 不受影响：`js-yaml` 不出现在任何其他 lockfile 中，不受限的扫描也没有在别处发现任何问题。 |
| 升级 Trivy 0.73.0（任务日志提示有可用版本） | 与本条公告无关；固定的 0.69.3 已能正确检出它。 |
