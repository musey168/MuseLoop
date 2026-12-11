---
title: "我的智能体配置档案是 LLM 写的。看起来完美，其实全错。"
authors: [sujoydc]
tags: [tutorial]
description: 机器生成的智能体配置档案会以你看不出来的方式失效。本文借「配置档案」网页界面走一遍流程，它补上的正是这类配置档案一直缺的审核闸门。
---

一周之内我把自己的智能体搞坏了两次。一次是我手动改的，一次是一个非常自信的语言模型帮的忙。
这篇写这两次事故，也写 museloop Web UI 里的「配置档案」标签页——它能把机器写出来的配置档案
从「看着对」变成「查过」。

{/* truncate */}

下面所有操作都是在 museloop v2.5.1 上跑的。

## 第一幕：我手动改

museloop 里的智能体配置档案就是一个不大的 markdown 文件。上面是 YAML frontmatter
（name、provider、model、allowed tools、MCP servers），下面是系统提示词。完整 schema 见
[profiles 文档](/docs/features/profiles)。

我想要一个工具列表更严的代码评审智能体。于是复制了一份内置配置档案，打开编辑器改了起来。
理论上五分钟的活。我改了文件名，调了提示词，保存，启动。

智能体起来之后还是老名字。frontmatter 里的 `name:` 字段仍然是旧名字，而 frontmatter 说了算。
我给文件改名的样子，像活在 2019 年、以为文件名还算数的年代。

十分钟没了。有点烦，但没什么可抱怨的：是我自己敲的，我认。

## 第二幕：我去问了个 LLM，像个现代人那样

顺理成章的下一步：配置别手写了。我让编程助手替我生成这份配置档案，把 schema 文档贴过去，
说「给我写一个严格的代码评审智能体」。

它给出一份漂亮的配置档案：干净的 YAML，详尽的提示词，分了严重级别，还有输出格式。
我欣赏了一会儿，然后凑近看。

{/* 2026-09-07 一次干净环境模型运行的真实输出。提示词："Write me
an agent profile markdown file for museloop (museloop, the musey168
tool) for a strict code-review agent. YAML frontmatter plus system prompt
body." 上下文里没有 schema，也没有文档。为控制长度截到 frontmatter，
它写的完整提示词正文确实不错。 */}

```yaml
---
name: strict-code-reviewer
description: A strict code review agent that enforces high standards for code quality, security, and best practices
model_id: us.anthropic.claude-sonnet-4-20250514
tools:
  - think
  - file_read
  - file_write
  - execute_bash
  - list_directory
system_prompt: |
  You are a strict, senior code reviewer. Your job is to review code changes with exacting standards. You do not approve code lightly.
  [... forty more genuinely good lines ...]
---
```

数一数问题在哪。我一开始一个都没发现。后来把它粘进校验器（下一节），校验器找到两个，
顺带也让我对自己的评审水平有点认识：

- `model_id:` 根本不是字段。schema 里叫 `model`。「差不多」只存在于马蹄铁里，这里不算。
- frontmatter 里的 `system_prompt:` 是最离谱的一条。按 museloop 的格式，系统提示词就是
  frontmatter 下面那段 markdown 正文。模型确实写出了一份好提示词，然后把整篇文章塞进了一个
  YAML 字符串里——相当于把信写在信封上就寄出去。

而让我服气的是另一件事：在跑校验器之前，我自己也仔细看过，还把 `tools:` 标成了第三个
凭空发明的字段。它不是。`tools` 是 schema 里完全正当的属性。机器幻觉出两个字段，人来审它的时候
又幻觉出一个。我们俩都不是 schema。

那段 YAML 每一行都能解析，没有一处报错。提示词本身确实比我手写的更好。可这份配置档案错在那些
我没法稳定看出来的地方，因为它看起来像是某个仔细的人写的。我没有理由去查，于是也就没查。
等我真的用眼睛查了，结论照样是错的。

我不动手之后，这个错误并没有消失，只是更会藏了。

## 真正的教训

生成配置已经自动化了，检查还没有。瓶颈从写挪到了审，而我的审法是「温情地看一眼」。

「配置档案」标签页要解决的就是这个问题。它不是几个按钮堆起来的编辑器。它承担的是机器写的
配置档案一直缺的那道审核闸门。

具体来说，不管配置档案是谁写的，它在能跑起来之前都要过同一套检查：保存时做 schema 校验，
问题用大白话讲清楚；实时预览随着你的输入渲染出最终文档；克隆流程会重写 frontmatter 里的 `name`，
让副本没法悄悄保留源配置档案的身份；排序搜索让你需要的配置档案被找出来，而不是被你重写一遍。
这些都不会让生成变得更好，好处在于失败落在哪里：错的配置档案现在会在保存时、当着你的面失败，
而不是等到运行时，在一个看起来正在干活的智能体内部失败。

## 走一遍流程

先装好 museloop（见[快速上手](/docs/intro)），再把服务端跑起来：

```bash
museloop-server
```

在浏览器打开 `http://localhost:9889`，按 `Alt+2` 切到「配置档案」标签页。下面这些操作都在浏览器里完成。

### 第 1 步：把机器交的作业贴进去

每个本地配置档案都有一个 **编辑** 按钮，点开会在弹窗里显示原始源码。（内置配置档案是只读的——
第 4 步讲的是拿到本地副本的正规做法。）编辑器里的 `${API_KEY}` 这类占位符按文件里写的样子显示，
解析后的值不会出现在编辑会话中。

我打开一个本地配置档案，把模型的输出整个贴上去：

![原始源码编辑器，里面贴的是 LLM 生成的配置档案，frontmatter 里能看到 model_id 和 tools](./editor-pasted.png)

### 第 2 步：看红边框干活

保存时校验直接拒了，用大白话说：**Additional properties are not allowed ('model_id',
'system_prompt' were unexpected)**。两个凭空发明的字段，名字点得清清楚楚，编辑器整圈标红，
保存按钮在它们消失前一直点不动。

![校验结果把 model_id 和 system_prompt 判为不认识的属性，编辑器标红，保存被拦下](./validation-findings.png)

三十秒。手动做这件事花掉了我一杯早咖啡和几句轻度咒骂——而且前面说过了，我手写的答案本身也是错的。

### 第 3 步：在护栏看着的情况下修掉它

我把 `model_id` 改名成 `model`，把提示词从 YAML 字符串里挪出来，放回它该待的文档正文。保存通过了。

新建流程里跑的是同一套检查，在坏配置档案存在之前就拦住它。**新建档案 → 从模板**
会给出一个带逐字段校验的配置表单——必填字段当场标红——还有一个随输入渲染最终文档的实时预览。
预览里显示什么，存下去就是什么：

![从模板新建的表单，必填字段带逐字段校验，下方是实时预览面板](./preview-pane.png)

### 第 4 步：用克隆代替复制

还记得第一幕里那个白改文件名的错误吗？**克隆** 按钮把整件事都办了：复制一份内置配置档案
（内置的是只读的，所以克隆才是受支持的路径），让你填新名字，然后把 frontmatter 里的 `name:` 字段
改成对应的。我手动踩进去的那个坑，在这条流程里被堵上了。

![内置配置档案上的克隆对话框，要求填新名字，并说明 frontmatter 里的 name 会同步更新](./clone-dialog.png)

### 第 5 步：启动它

回到列表，我的 `strict-reviewer` 带着 `local` 标记出现了，排序搜索能按名字或描述找到它，
从「智能体」标签页启动之后拿到的正是我描述的那个智能体，工具策略也真的生效了。

## 代价

写一小节实话，因为这个博客要求这样。这个界面在合并前经历了七轮维护者评审
（[#692](https://github.com/musey168/museloop/pull/692)）。发现的问题大多是异步竞态：陈旧的搜索结果
落在新查询下面、切换标签页把进行中的保存组件卸载掉、一个已经稳定的预览在切换模板后还活着，
本不该活下来。最后我们抽了一个共享的「过期」原语，用大约 290 个测试把每一种时序都钉住。

这里面大概藏着个笑话：造了一道审核闸门，然后自己被它审了七轮。维护者比我先发现。

## 收获

如果你的智能体配置档案是 LLM 写的——大概率是——那缺的就不是更好的生成器。缺的是一个地方，
能在任何作者的产出（你的也好，机器的也好）跑起来之前检查一遍。现在这个已经在盒子里了：`Alt+2`。

去试试吧。要是校验器抓到你家模型凭空发明的字段，我很想听听是哪个字段。
[讨论区](https://github.com/musey168/museloop/discussions) 就是干这个的。

## 关于作者

Sujoy Datta Choudhury 是 Amazon Ads 的软件开发工程师，做实时广告投放系统，
在金融科技和工作流编排领域有二十多年经验。他为 museloop 贡献了配置档案（Profiles）界面。
他现在关注 LLM 智能体的可靠性：机器生成的配置、计划和代码，跑起来之前怎么被验证。
