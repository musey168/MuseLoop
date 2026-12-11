---
slug: welcome
title: 欢迎来到 museloop 博客
authors: [museloop-maintainers]
tags: [community]
description: 这个博客为什么存在、什么内容适合放这里，以及怎么发一篇文章。
---

参考文档讲清楚了 museloop 是做什么的。故事还有另一半，参考文档放不下——要花一个小时的实操走查、
需要三张图才讲得清的设计决策、一次在真实任务上跑通的编排以及两次没跑通的复盘。这些内容就放这个博客。

给 museloop 提交过贡献的人都能在这里发文。文章放在 `docusaurus/blog/`，走和仓库其余内容一样的 PR 评审流程。

{/* truncate */}

## 这里放什么

- **教程与操作指南**——一个任务从头做到尾，命令是读者能直接跑起来的。
- **深入解析**——某个子系统怎么工作、为什么这么设计。会话、MCP server、provider 适配器这几块，
  深度都超出各自参考页能承载的量。
- **编排模式的实际用法**——把 [handoff](/docs/patterns/handoff)、
  [assign](/docs/patterns/assign) 和
  [send-message](/docs/patterns/send-message) 组合成能落地的方案。
- **案例复盘**——你做了什么、代价是什么、在哪里翻的车。翻车那部分才最有参考价值。

## 这里不放什么

**版本公告。**[`CHANGELOG.md`][changelog] 和
[GitHub Releases][releases] 已经覆盖了这类内容，一个照抄 changelog 的博客只会变成过期的 changelog。
我们是有意不写这类东西。

**产品营销。**不做产品推介，不做竞品对比，不写读者无法从仓库里核实的话。

## 发一篇文章

[贡献指南][contributing] 里有具体做法：目录结构、front matter、在 `blog/authors.yml` 里登记自己，
以及构建时会强制的写作规范。简单说，一篇文章就是一个目录、一个 Markdown 文件，加一个 PR。

拿不准某个想法适不适合放在这里，就先开个 [discussion][discussions] 问一句再动笔。这比写完被退回来省事。

[changelog]: https://github.com/musey168/museloop/blob/main/CHANGELOG.md
[releases]: https://github.com/musey168/museloop/releases
[contributing]: https://github.com/musey168/museloop/blob/main/CONTRIBUTING.md#writing-a-blog-post
[discussions]: https://github.com/musey168/museloop/discussions
