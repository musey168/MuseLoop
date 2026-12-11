# 参与贡献

欢迎参与。无论是报 Bug、提需求、改代码还是补文档，都请先读完本文，再提 Issue 或 PR。

## 报 Bug 与提需求

用 GitHub Issue 反馈问题或提功能建议。提交前先搜一遍现有的、以及最近关闭的 Issue，避免重复。写清楚下面这些信息，能省掉一轮来回：

- 可复现的最小例子或操作步骤
- 你用的版本
- 你为复现所做的改动
- 环境或部署上任何异常之处

## 通过 Pull Request 贡献

提 PR 前，请确认：

1. 代码基于最新的 `main`。
2. 已经查过现有和刚合并的 PR，问题没有被别人处理。
3. 较大的改动先开 Issue 讨论，别让工作白做。

提交 PR 的流程：

1. Fork 仓库。
2. 只改你要改的地方。顺手把整个文件重新格式化会让人看不出你的实际改动。
3. 本地测试通过。
4. 对照 [`REVIEW.md`](REVIEW.md) 自查。那份文件是历史评审的教训沉淀，人工评审与 AI 评审都按它执行。
5. 提交信息写清楚做了什么。
6. 发 PR 并回答模板里的问题。
7. CI 报错要跟进，别提完就消失。

GitHub 上关于 [Fork 仓库](https://help.github.com/articles/fork-a-repo/) 和 [创建 PR](https://help.github.com/articles/creating-a-pull-request/) 的官方文档可供参考。

## 属性测试

改动涉及稳定的不变量、且输入空间很大时（比如状态解析、作用域隔离、状态机迁移），补一个 Hypothesis 属性测试。把不变量写在测试的 docstring 里，输入要超出几个手写样例。日常本地跑 pytest 用 Hypothesis 默认值，CI 会自动切到确定性的 `ci` profile。想跑一轮探索性测试：

```bash
HYPOTHESIS_PROFILE=nightly uv run pytest <测试文件>
```

失败时，把打印出来的 `@reproduce_failure` 块贴回测试上方重跑，或用打印的 `--hypothesis-seed=<seed>` 配原命令重跑。合适的失败样例要留成回归测试。

## 变更碎片

有价值的改动请在 `changelog.d/<PR>.<type>.md` 里加一条，`<type>` 取 `Added`、`Changed`、`Deprecated`、`Removed`、`Fixed`、`Security` 之一，正文是一行 Markdown 列表项。例如 `changelog.d/1469.Changed.md` 内容是 `- 发布时汇总 PR 变更碎片。` 格式见 [`changelog.d/README.md`](changelog.d/README.md)。发版时会把碎片和 `CHANGELOG.md` 里手写的 `[Unreleased]` 条目一起汇总，因此 PR 里不用直接改 `CHANGELOG.md`。

## mypy 棘轮

CI 的**代码质量**任务跑的是 `uv run python scripts/mypy_ratchet.py`，不是裸的 `uv run mypy src/`，这一步**会阻塞合并**。

仓库里存量类型错误按文件、按错误码记在 [`mypy-baseline.json`](mypy-baseline.json)。棘轮把新的 `mypy src/` 结果与基线比对：

- **新增错误直接失败。** 已基线文件里出现新错误码、同类错误变多、或者错误出现在基线里没有的文件，都算新增。把 A 文件的新错误换成 B 文件删掉一条错误**不能**互相抵消——比对是按文件按错误码做的，不看全仓库总数。
- **存量错误放行。** 不要求你顺手修别人的模块。
- **错误变少放行**，这一步会打印把改进记进基线的命令。

推之前本地先跑：

```bash
uv run python scripts/mypy_ratchet.py        # 与 CI 相同的检查
uv run mypy src/                             # 想看原始输出就跑这个
```

**降低基线**（好事，随便做）：修完错误后

```bash
uv run python scripts/mypy_ratchet.py --update
```

把 `mypy-baseline.json` 和修复一起提交。

**提高基线**要评审明确同意。`--update` 会老老实实写入更大的数字，文件本身拦不住你，拦的是评审。PR 里如果有任何计数上升，请在描述里写明是哪个文件、哪个错误码，以及为什么这个错误不能合理修复、也不能窄化屏蔽。在被报错的那一行加 `# type: ignore[code]` 加注释，绝大多数情况下都比提高基线好——问题现场可见，而不是埋在一个没人读的 JSON 里。

> 注意：仓库根目录的 `mypy.ini` 才是 mypy 真正加载的配置；`pyproject.toml` 里的 `[tool.mypy]` 被它遮蔽，改那里没有效果。

## 安全录制测试夹具

不少编程助手的测试用**真实命令行输出**做的夹具（见 `test/providers/fixtures/`）。这类输出可能带着个人或敏感数据：登录横幅里的账号邮箱，藏在 ANSI 转义序列里、评审时肉眼容易漏掉的令牌。历史上就发生过真实事故，个人邮箱被这样合进仓库。

录制或更新实机夹具时：

- 尽量用**一次性账号**录制，不要用个人或公司账号。
- 提交前**清掉登录、横幅、身份相关的行**：真实邮箱换成 `user@example.com`，账号名换成占位符。
- **看原始字节，而不是只看渲染结果**。密钥可能紧挨着 ANSI 转义码，正常终端渲染和 diff 里都看不见。
- 优先使用扫描器认定为安全的保留占位符：`user@example.com`；AWS 场景用官方示例 `AKIAIOSFODNN7EXAMPLE`。

每个 PR 都会跑 gitleaks 密钥扫描，每周还会扫全历史（见 [SECURITY.md](SECURITY.md)）。本地可以这样跑：`scripts/security-scan.sh gitleaks`；也可以装上可选的 pre-commit 钩子（[`.pre-commit-config.yaml`](.pre-commit-config.yaml)，执行 `pre-commit install`），在密钥进提交之前拦住。万一真的泄漏了，先**轮换或吊销凭据**，再按 [SECURITY.md](SECURITY.md) 的泄漏处置流程决定是否需要重写历史。

## 写文档

假设读者是第一次打开这一页的人，而不是已经知道这次改动的人。照 [REVIEW.md 的 A10 检查](REVIEW.md) 执行：说清读者需要什么、怎么做、做完应该看到什么。

## 写博客

文档站点有 `docusaurus/blog/` 用来放不适合塞进参考文档的内容：教程、设计深挖、真实项目里的使用记录。文章照常走 PR 评审。

**适合写：** 教程与操作指南、某个子系统怎么工作的深挖、把编排模式组合成真实方案、编程助手或 MCP 集成记录、案例复盘——包括没走通的部分。

**不适合写：** 版本公告（`CHANGELOG.md` 和 GitHub Releases 已经覆盖）和产品营销。

新增文章：

1. 建 `docusaurus/blog/YYYY-MM-DD-short-slug/index.md`。用**目录**而不是单个 `.md`，这样图片放在文章旁边，可以用相对路径引用（`![说明](./diagram.png)`）。
2. 补 front matter：`title`、`authors`，可选 `tags`、`slug`、`description`、`image`。

   ```yaml
   ---
   title: 三智能体评审流水线怎么编排
   authors: [your-github-handle]
   tags: [tutorial, orchestration-patterns]
   description: 一句话，用于搜索结果与社交预览。
   ---
   ```

3. 确认 [`docusaurus/blog/authors.yml`](docusaurus/blog/authors.yml) 里有你的条目。作者没有条目时构建**直接失败**，不是可选项。同名重复之前先查一遍；仓库里已有的条目信息不对就顺手改掉。
4. 标签从 [`docusaurus/blog/tags.yml`](docusaurus/blog/tags.yml) 里挑。标签未登记时构建**失败**；新增标签可以，同一 PR 里加上并说明理由。不写标签也可以。
5. 前一两段之后放 `{/* truncate */}`，它上面的内容会成为博客列表的摘要，必须能独立成段。缺了构建**失败**。要用这种 MDX 注释写法，不要用 HTML 的 `<!-- -->`——站点把 `.md` 当 MDX 处理，HTML 注释是语法错误。
6. 结尾给结论或下一步，再写一小段**关于作者**，介绍署名作者与这项工作的关系，只用他们确认过或已经公开的信息。front matter 里的署名保留。
7. 推送前本地验证：

   ```bash
   cd docusaurus
   npm install
   npm run build   # onBrokenLinks: 'throw'，死链会让构建失败
   npm run serve   # 预览构建后的站点
   ```

写法要求：

- 从一个真实的任务、故障或决策写起，先讲发生了什么、学到什么，再补背景。教程类要先讲清读者做完能干什么、会看到什么结果。
- 从预览里把正文连同作者介绍通读一遍，删掉重复的环境铺垫，留下能解释决策、支撑结论、帮读者动手的细节。示例数据与示意素材要标注清楚。
- 面向全球读者，不用地域性俚语和俗语。
- 少用「很简单」「轻松」，直接说这一步实际要做什么。
- 少用绝对判断（「永远」「从不」「保证」），不拿别的产品做对比。
- 命令和代码示例要对着已发布版本跑过，并写明用的哪个版本。
- 站内文档用站点路由链接，例如 `[交接](/docs/patterns/handoff)`，不要写 `../../docs/patterns/handoff.md` 这种相对路径——Docusaurus 在博客里解析不出来。`scripts/validate_markdown_links.py` 因此跳过 `docusaurus/blog/`，这类链接靠站点构建检查。
- 图片要写 alt 文本；不要放带个人数据的截图，清洗规则与测试夹具相同。

文章与其它改动一样，按仓库的 MIT 许可证贡献。

## 从哪开始

翻现有 Issue 是最好的入口。标了「help wanted」的 Issue 通常可以直接上手。

## 行为准则

见 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。

## 安全问题

发现潜在安全问题**不要**开公开 Issue，按 [SECURITY.md](SECURITY.md) 的渠道私下报告。

## 许可

许可证见 [LICENSE](LICENSE)。合并前我们会与你确认贡献的许可归属。
