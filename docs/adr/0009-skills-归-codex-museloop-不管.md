# 0009. skills 是 codex 内部的事，museloop 不管

## 背景

LoopForge 的角色定义里有 Skills 与 MCP 字段，选型时按「逐项取用」抄了过来。
但 Musey 的判断是：skills 终究是 codex 内部的东西，museloop 构建的是**调用 codex 的东西**。

## 决定

**museloop 不管理、不校验、不挂载 skill。**

- 角色定义里去掉 Skills、MCP、模型三类字段。
- agent 用什么 skill、什么模型、走什么 MCP，全部由 codex 自己的配置决定
  （`~/.codex/config.toml`、`~/.codex/skills/`、插件），museloop 不复制、不分发、不检查。
- 角色只保留 museloop 真正能兑现的部分：提示词、规则、产物路径、门禁命令、续跑策略。

## 后果

- 避免两套配置打架：同一个 skill 在 museloop 里写一遍、在 `~/.codex` 里又写一遍，迟早不同步。
- 「agent 会不会用某个 skill」是 codex 的能力边界，调度层保证不了，也不该假装能保证。
- 角色文件因此变薄：一个 YAML，几十个字段，没有嵌套的依赖树。

## 参考

- `docs/功能选型.md` —— 多 agent 模型一条（备注见该行）
- `docs/research/选型答疑.md` —— matt skills 两类分工的核对
