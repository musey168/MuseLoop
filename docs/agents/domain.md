# Domain Docs

工程类技能在探索代码库时，如何消费本仓库的领域文档。

## 探索前先读

- 根目录的 **`GLOSSARY.md`**；若存在 **`GLOSSARY-MAP.md`** 则读它指向的各 context 的 `GLOSSARY.md`（只读与当前主题相关的）。
- **`docs/adr/`**：读与你要动的区域相关的 ADR。多 context 仓库还要看 `src/<context>/docs/adr/`。

这些文件不存在就**静默继续**：不要提示缺失，也不要主动提议先创建。`/domain-modeling`（由 `/grill-with-docs`、`/improve-codebase-architecture` 进入）会在术语和决策真正落定时按需创建。

## 文件结构

单 context 仓库（本仓库属于这种）：

```
/
├── GLOSSARY.md
├── docs/adr/
│   ├── 0001-event-sourced-orders.md
│   └── 0002-postgres-for-write-model.md
└── src/
```

多 context 仓库（根目录存在 `GLOSSARY-MAP.md`）：

```
/
├── GLOSSARY-MAP.md
├── docs/adr/                          ← 全局决策
└── src/
    ├── ordering/
    │   ├── GLOSSARY.md
    │   └── docs/adr/                  ← context 级决策
    └── billing/
        ├── GLOSSARY.md
        └── docs/adr/
```

## 用词表的词

输出里出现领域概念时（issue 标题、重构提案、假设、测试名），用 `GLOSSARY.md` 里定义的术语，不要漂移到词表明令回避的同义词。

如果需要的概念还不在词表里，这本身是个信号：要么是你在造项目并不用的语言（重新想想），要么是真有缺口（记下来，留给 `/domain-modeling`）。

## 指出 ADR 冲突

输出与已有 ADR 冲突时，明确说出来，而不是默默覆盖：

> _与 ADR-0007（event-sourced orders）冲突，但值得重开，因为…_
