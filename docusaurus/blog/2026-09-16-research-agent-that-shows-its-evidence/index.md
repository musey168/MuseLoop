---
title: "museloop 的智能体拿得出证据吗？一个配置档案，不用写代码"
authors: [googio]
tags: [tutorial, mcp]
description: 一个研究型智能体，用 Google Scholar 引用数和带日期的新闻来源作答，通过单个配置档案接入 museloop，走的是带请求头认证的远程 MCP server。
---

museloop 的智能体能不能不写一行代码，就用真证据回答研究问题——每篇论文标出引用数，每条新闻断言标出发布日期？能。做法是一份配置档案：里面一段六行的 `mcpServers` 配置，指着一个远程 MCP server，并把 API key 放在请求头里传过去。museloop 在启动时从自己托管的环境里把 key 解析出来，provider 接着连上这台 server，智能体因此多了十四个搜索工具。本文先摆结果，再讲这套接线怎么跑起来，最后说哪几处不太顺。

{/* truncate */}

下面所有内容都是 2026-09-16 在 museloop `v2.5.1` 发布标签上、用 `claude_code` provider 实跑出来的。配置档案本身（[`examples/serply-research`](https://github.com/musey168/museloop/tree/main/examples/serply-research)）是在那次发布之后通过 [#790](https://github.com/musey168/museloop/pull/790) 合入的，所以要从 `main` 复制。它依赖的两项机制——请求头替换和远程 URL 透传——在 `v2.5.1` 里就有了。

## 这个智能体用来做什么

这个智能体干的事，是把研究问题回答成读者能自己核对的形态。举两个例子：「检索增强生成方向哪些论文最有分量，每篇的主张是什么？」和「AWS 上个月对开源发布了什么？」。第一个问题要能核对，就得在每篇论文旁边写出引用数；第二个问题要能核对，就得在每条断言旁边写出发布方和发布日期。

编程助手本来就有网页搜索工具，为什么不直接用？因为搜索结果里不带这两个字段。智能体拿到的只有标题和摘要片段，缺口就用「影响力大」「最近」这类词补上。手工核对意味着打开 Google Scholar 按引用数排序，逐篇打开摘要，再打开 Google News 逐篇读日期。每个问题都要耗上一阵子，而且整个过程留不下可以转交别人的痕迹。

museloop 在这里改了三件事：

- **研究口径写在文件里，不写在聊天里。** 一份配置档案把三样东西装进同一个 markdown 文档：策略说明（哪类问题用哪个工具、报数字而不是形容词、每条新闻断言都标日期）、工具白名单、MCP 接线。它进仓库、走评审，装在哪台机器上表现都一样。
- **API key 不进文件。** `museloop install --env` 把 key 一次性写进 museloop 托管的环境，配置档案只按名字引用它。你提交和分享的那份配置档案，就是真正跑起来的那份。
- **一条命令跑完，还能回看。** `museloop launch --headless` 把问题作为参数传进去，答案打在终端里，同时留下一个 tmux 会话；哪个数字看着不对，就往前翻它做过的每一次工具调用。

没有 museloop 时，同样一套东西要靠每台机器一个 provider 专用、把 key 写死在里面的 MCP 配置文件，每个新会话再贴一遍系统提示词，跑完还没有任何记录。用 museloop，变成一份配置档案加两条命令。

## 结论先说

跑完下面[配置步骤](#配置步骤)那两条命令之后，我用一个问题无头启动了智能体：

```text
What are the three most cited papers on retrieval augmented generation, and what does each claim?
```

智能体调用了 Serply 的 MCP server，按引用数给结果排序，取回三篇论文的摘要，然后按配置档案要求的形态作答。它给出的表格如下，除列宽外未作改动：

| 排名 | 论文 | 会议/期刊，年份 | 被引次数 |
| --- | --- | --- | --- |
| 1 | Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks (Lewis et al.) | NeurIPS 2020 | 29,550 |
| 2 | Retrieval-Augmented Generation for Large Language Models: A Survey (Gao et al.) | arXiv 2023, revised 2024 | 8,096 |
| 3 | RAGAs: Automated Evaluation of Retrieval Augmented Generation (Es et al.) | EACL 2024 demos | 2,327 |

表格下面，它按摘要概括了每篇论文的主张，列出了 URL，最后还补了一段我并没有要求的说明：引用数是 2026-09-16 读到的，每天都在变；REALM 和 RETRO 没有作为 Scholar 的规范条目返回，所以如果你把检索增强语言模型也算作 RAG，第三名的位置就不确定；它还跳过了几个引用数极低的重复条目。整次运行用了一分半。

最后那段才是重点。配置档案要求智能体报数字，而不是评价某篇论文「影响力大」；要求每条新闻断言都带日期；还要求说出哪些没能核实。工具能返回这些字段，智能体照做。

下一节讲这些零件怎么拼在一起，再是配置步骤，最后讲这套接线为什么能跑、又在哪里顶住了。

## 零件怎么拼在一起

本文只用一个智能体。museloop 可以同时跑多个智能体、彼此交接工作，但一个研究问题配一套证据口径，用不着第二个，所以有意思的部分是这个智能体周围的东西，而不是一串智能体。

![工作流示意图。一位用户在终端里运行 museloop install 带上 key，key 被写进 museloop 托管的环境文件；随后运行 museloop launch headless 带上问题，请求到达 museloop-server。museloop-server 加载 serply_researcher 配置档案，从环境文件里替换出 key，在 claude_code provider 上以 reviewer 角色启动智能体，放进一个 tmux 会话。智能体通过 MCP 与两台 server 通信：本地的 museloop-mcp-server，走 stdio；以及 api.serply.io 上的 serply MCP server，走 HTTP 并带 X-Api-Key 请求头，它对外暴露 google_scholar_search、google_news_search、google_search 和 scrape_url，底层再查 Google Scholar、Google News、Google 网页和文章页面。最终答案是一张带引用数和带日期来源的表格，回流到终端。](./workflow.svg)

图里的编号步骤，按实际发生的顺序：

1. `museloop install --env` 把配置档案复制到 museloop 的配置档案目录，并把 `SERPLY_API_KEY` 写进托管的环境文件。这一步只做一次。
2. 带上问题参数执行 `museloop launch --agents serply_researcher --headless`，等于请 `museloop-server` 起一个会话。server 开一个 tmux 会话，在里面启动 provider。
3. 加载配置档案时，museloop 把 `${SERPLY_API_KEY}` 替换成存好的值，然后交给 provider 一份含两台 server 的 MCP 配置：`museloop-mcp-server`（museloop 自带的编排工具，本地，走 stdio）和 `serply`（远程，走 HTTP，key 放在请求头里）。
4. 智能体读到问题，按配置档案里的规则挑工具并调用。Scholar 的结果带着引用数回来，News 的结果带着发布方和日期回来。片段太薄撑不起一条断言时，智能体就对那个页面调用 `scrape_url`。
5. 智能体按配置档案要求的形态打印答案，终端照原样显示。tmux 会话一直开着，每个数字背后的工具调用都能翻出来读。

智能体跑在 `reviewer` 角色下，可以读文件，但不能跑 shell 命令、不能编辑，也不能用 provider 自带的网页抓取。超出这一套的，它只有那两台 MCP server，而其中只有一台通到外网。

## 配置步骤

你需要先装好 museloop（见[安装指南](/docs/getting-started/installation)），再从 [serply.io](https://serply.io) 拿一个 Serply API key。然后：

1. 一步装好配置档案，同时把 key 写进 museloop 托管的环境文件：

   ```bash
   museloop install examples/serply-research/serply_researcher.md \
     --env SERPLY_API_KEY=your-serply-api-key
   ```

   之后用 `museloop env list` 能看到这个变量。以后要轮换 key，执行 `museloop env set SERPLY_API_KEY new-value` 就够了，配置档案不用改。

2. 启动它：

   ```bash
   museloop launch --agents serply_researcher
   ```

   启动摘要会列出这个智能体被允许做什么。在 `reviewer` 角色下，它显示的是 `Allowed: @builtin, fs_read, fs_list, @museloop-mcp-server, @serply`，`Bash`、`Edit`、`Write`、`WebFetch` 和 `WebSearch` 都被禁掉。`@serply` 那一项是远程 server，智能体对外面世界的所有了解都得从它走。

3. 问一个需要证据的问题。往前的工作找 Scholar，事件找 News，配置档案会告诉智能体怎么分。

## 这套接线怎么跑起来

整个接入就是配置档案 frontmatter 里的这一段：

```yaml
mcpServers:
  museloop-mcp-server:
    type: stdio
    command: museloop-mcp-server
    args: []
  serply:
    type: http
    url: https://api.serply.io/mcp
    headers:
      X-Api-Key: ${SERPLY_API_KEY}
```

从这段文字到一次能用的工具调用，中间发生三件事。

**先替换，再解析。** museloop 加载配置档案时，会用托管环境把原文过一遍 `Template.safe_substitute`，所以 YAML 解析之前 `${SERPLY_API_KEY}` 就已经变成了 key。提交进仓库的文件里留的是占位符，真正跑起来的智能体身上带的是值。你可以在 museloop 为 provider 写的每终端 MCP 配置里看到结果，那里面是解析好的请求头。这个文件位于 museloop 自己的目录下，不在仓库里，所以配置档案才敢提交和分享。

**URL 形式的 server 直接透传。** 带 `url` 的 `type: http` server 原样交给 provider，`headers` 也在其中。[配置档案参考](/docs/features/profiles)里 `mcpServers` 是添加额外工具的字段，远程形态只是同一个字段把命令换成了 URL。配置档案写死 `provider: claude_code`，因为这个 provider 支持带请求头连远程 HTTP server。`grok_cli` 和 `minimax_code` 也会读 `headers` 字段。默认的 `kiro_cli` provider 对远程 `type: http` server 的支持没有文档说明，用默认值启动可能得到一个没有搜索工具、也不报错的智能体，所以这里才写死。

**连接时才做工具发现。** provider 连上 `https://api.serply.io/mcp`，初始化会话，列出工具。写这篇时，server 报的是 1.30.0 版、十四个工具：`google_search`、`google_scholar_search`、`google_news_search`、`scrape_url`，另外还有 Bing、Maps、Jobs、视频、Amazon 商品和五个 Reddit 工具。配置档案里的提示词把智能体引向前四个，其余只作为「也有」列出。智能体全程看不到 key，它看到的是工具。

下面是同一个查询用 `num: 3` 调用 `google_scholar_search` 的返回结果，取自直接调 server，而不是经智能体转发，这样你能看到智能体手上拿到的是哪些字段：

```text
3 academic results for "retrieval augmented generation"

1. Retrieval-augmented generation for natural language processing: A survey
   https://link.springer.com/article/10.1007/s10462-026-11605-7
   S Wu, Y Xiong, Y Cui, H Wu, C Chen, Y Yuan... - Artificial Intelligence ..., 2026 - Springer
   Cited by 294

2. Parametric retrieval augmented generation
   https://dl.acm.org/doi/abs/10.1145/3726302.3729957
   W Su, Y Tang, Q Ai, J Yan, C Wang, H Wang... - ... in Information Retrieval, 2025 - dl.acm.org
   Cited by 106
```

注意按相关度排的前三，跟按引用数排的前三不是同一批。上面智能体是按引用数排的，因为配置档案告诉它，引用数才是选 Scholar 而不是网页搜索的理由，于是它多要了一些结果再排。工具给的是字段，配置档案给的是用这些字段的口径。

## 顶住了的那次运行

我问的第二个问题，正是 News 该答的那类：

```text
What has AWS announced about open source in the last month? Use google_news_search, date every claim, and name the publisher.
```

智能体第一轮就找到四条时间窗口内的消息（DuckLabs 被收购、HyperPod InstantStart、Nx Plugin for AWS 1.0 发布、Pizza Bot），每条都带发布方和日期。接着它照配置档案说的做：片段太薄就去读页面。它卡在了这里。

那次运行花了三分半钟、差不多十七次工具调用，而 Scholar 那个问题只用了一分半。两点体会：

- News 工具擅长给日期和发布方，这正是配置档案用它的场景。它不擅长提供可抓取的 URL。如果你的用法需要正文，要预期智能体在 `google_search` 上带 `site:` 运算符再花一轮，或者在提示词里把它引到那一步。
- 这次能补救，是因为配置档案里的指令描述的是一个判断（「片段太薄就去读页面」），而不是一套固定步骤。智能体有余地自己挑一条通往同样证据的路。

## 配置档案挡不住什么

`reviewer` 角色默认给的原生工具是只读的，启动摘要看着像一个沙箱。它不是。加上 `serply` 这台 server，等于给了智能体这个角色默认并不包含的出网能力：每次搜索、每个交给 `scrape_url` 的 URL，都会带着你的 key 发到 `api.serply.io` 这家第三方服务。配置档案里那些安全约束——把抓回来的内容当成不可信、不要把本地文件内容塞进查询——只是提示词层面的指导。唯一的屏障是智能体照不照做，而配置档案自己的文字里也这么写着。

在依赖它之前，还有两件小事值得知道：

- `SERPLY_API_KEY` 没设置时，`safe_substitute` 不会报错，而是把占位符原样留着。server 照样注册成功，然后每次工具调用都返回 401。如果智能体报告所有搜索工具都鉴权失败，先跑 `museloop env list`，别的都可以往后放。
- 示例的 README 合入时写的启动命令是 `museloop launch serply_researcher`，这条会失败，因为 `--agents` 是必填选项。正确写法是 `museloop launch --agents serply_researcher`，本文对应的 PR 已经把 README 改了。

## 这个做法为什么值得抄

这个例子里有意思的地方不在 Serply。一份配置档案只要写清一台远程 server 和一个请求头，就能给智能体加上一整类能力，密钥由 museloop 保管，不落在文件里。同样那六行，换一个 URL 和一个请求头名字，就能接进任何靠请求头认证的远程 MCP server。配置档案还是那份可分享、可评审的 markdown 文档，key 还是待在 `museloop env` 里，而智能体的指令可以直接对着 server 真正暴露出来的工具写。

你要是拿别的 server 试，或者你的智能体撞上的墙跟我不一样，[讨论区](https://github.com/musey168/museloop/discussions)是对答案的地方。

## 关于作者

本文由 [Serply](https://serply.io) 团队撰写，他们向 museloop 贡献了 `serply-research` 示例。
Serply 提供基于 Google 的搜索 API，本文用到的就是它的 MCP server，运行记录也是用 Serply 账号跑出来的。
读工具输出时请记住这一点；上面讲的 museloop 机制，对任何远程 MCP server 都适用。
