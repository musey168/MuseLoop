# 领域文档

工程类技能在探索代码库时该怎么用本仓库的领域文档。

## 动手探索前，先读这些

- 仓库根目录的 **`GLOSSARY.md`**；或者
- 根目录存在 **`GLOSSARY-MAP.md`** 时读它：它指向每个上下文各自的 `GLOSSARY.md`，读与当前话题相关的那几个。
- **`docs/adr/`**：读与你要动的区域相关的 ADR。多上下文仓库还要看 `src/<context>/docs/adr/` 里的上下文级决策。

这些文件不存在时**照常往下走**。不要报告缺失，也不要一上来就建议创建。`/domain-modeling` 技能（由 `/grill-with-docs` 和 `/improve-codebase-architecture` 引入）会在术语或决策真正确定时再按需创建。

## 文件结构

单上下文仓库（多数仓库）：

```
/
├── GLOSSARY.md
├── docs/adr/
│   ├── 0001-event-sourced-orders.md
│   └── 0002-postgres-for-write-model.md
└── src/
```

多上下文仓库（根目录有 `GLOSSARY-MAP.md`）：

```
/
├── GLOSSARY-MAP.md
├── docs/adr/                          ← 系统级决策
└── src/
    ├── ordering/
    │   ├── GLOSSARY.md
    │   └── docs/adr/                  ← 上下文级决策
    └── billing/
        ├── GLOSSARY.md
        └── docs/adr/
```

## 用术语表里的说法

输出里提到领域概念时（issue 标题、重构提案、假设、测试名），用 `GLOSSARY.md` 里的定义。不要换成术语表明确排除的同义词。

如果你需要的概念还不在术语表里，这本身就是个信号：要么你在用项目并不用的说法（重新想想），要么确实缺了（记下来交给 `/domain-modeling`）。

## 标出与 ADR 冲突

输出与现有 ADR 矛盾时，明确点出来，而不是默默覆盖：

> _与 ADR-0007（事件溯源订单）矛盾，但值得重开讨论，因为……_
