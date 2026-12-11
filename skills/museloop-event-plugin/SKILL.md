---
name: museloop-event-plugin
description: 新建一个 museloop 插件。当用户想加一个能响应 museloop 生命周期或消息事件的插件、想搭一个插件包结构、想了解插件有哪些要求、或者想把外部系统（Discord、Slack、仪表盘、日志、指标）接进 museloop 时，用这个技能。用户问有哪些插件事件可用、插件发现机制怎么工作、或者怎么把插件装进 museloop 环境时，也用这个技能。
---

# museloop 插件创建器

新建一个 museloop 插件的指南。"插件"指一个跟 museloop 一起安装的 Python 包，
通过带类型的异步钩子订阅 museloop 的生命周期和消息事件。

## 你要构建什么

一个 museloop 插件是一个独立的 Python 包，它要满足：

1. **继承 `museloop.plugins` 里的 `MuseloopPlugin`**
2. **用 `@hook("<event_type>")` 装饰器注册异步钩子方法**
3. **通过 `museloop.plugins` 这个 Python entry-point 组被发现**，在 `museloop-server`
   启动时加载
4. **以即发即忘的方式运行** —— 插件抛出的异常会被捕获并记成警告，绝不会回传给 museloop

常见用途：把 agent 之间的消息转发到聊天应用、日志/可观测性、外部仪表盘、指标导出、
会话或终端生命周期告警。

## 开始之前

先把这些信息收集齐：

- 你需要哪些事件？完整目录见 `references/hook-events.md`。
- 插件需要在事件之间保留状态吗？（HTTP 客户端、数据库连接、缓冲区）—— 需要的话用
  `setup()` / `teardown()`。
- 它怎么配置？v1 没有注入式配置 API —— 在 `setup()` 里读环境变量，也可以用
  `python-dotenv`。
- 你的集成失败语义是什么？记住 museloop 会吞掉钩子异常 —— 记日志、重试还是丢弃，
  得你自己决定。

## 硬性要求

下面是插件要被加载和派发必须满足的约定，每一条都不能少。宣布插件完成之前逐条核对。

### 1. 包结构

最小可用结构：

```
my-museloop-plugin/
├── pyproject.toml          # Build config + entry-point declaration
├── my_museloop_plugin/
│   ├── __init__.py         # Can be empty
│   └── plugin.py           # Contains the MuseloopPlugin subclass
├── tests/                  # Optional but strongly recommended
│   └── test_plugin.py
├── env.template            # Optional; only if the plugin reads env vars
└── README.md               # Optional; install + config instructions for users
```

本仓库里的 `examples/plugins/museloop-discord/` 是一份完整的参考实现。

### 2. 插件类约定

- 必须继承 `museloop.plugins` 的 `MuseloopPlugin`。
- 必须能无参构造 —— 注册表用 `cls()` 实例化插件。不要定义带必填参数的 `__init__`。
- 可以覆盖 `async def setup(self) -> None` —— 在 `museloop-server` 启动后、实例化完成后
  调用一次。
- 可以覆盖 `async def teardown(self) -> None` —— 在 `museloop-server` 关闭时调用一次。
- 其他方法都不是必需的。钩子通过 `@hook` 装饰器按需开启。

`setup()` 抛异常会让该插件在服务端进程生命周期内被禁用（记一条警告，其他插件照常加载）。
`teardown()` 抛异常会被记下来，但不会阻止其他插件拆卸。

### 3. 钩子方法约定

一个钩子方法必须：

- 是 `async def` —— v1 不支持同步钩子。
- 用 `@hook("<event_type>")` 装饰，`event_type` 用 `references/hook-events.md` 里的准确字符串。
- 只接受一个位置参数：与该事件类型匹配的类型化事件 dataclass。
- 返回 `None`。
- 是插件类上的普通方法（注册表通过在实例上调用 `inspect.getmembers` 来发现钩子）。

同一个插件上的多个钩子方法可以订阅同一个事件类型 —— 每个都会被独立派发。钩子之间的
执行顺序没有保证。

钩子里抛出的异常会被注册表捕获并记成警告。它们不影响 museloop 的主流程，也不会阻止同一
事件的其他钩子继续执行。

### 4. Entry-point 注册

在 `pyproject.toml` 的 `museloop.plugins` entry-point 组下声明插件类：

```toml
[project.entry-points."museloop.plugins"]
my_plugin = "my_museloop_plugin.plugin:MyPlugin"
```

- 键（`my_plugin`）是插件名，会出现在 museloop 的启动日志里
  （`Loaded museloop plugin: my_plugin`）。它没有别的运行时作用。
- 值必须解析到一个 `MuseloopPlugin` 的子类。目标不是 `MuseloopPlugin` 子类的 entry point
  会被跳过并给出警告。
- 一个包可以在 `museloop.plugins` 下声明多个 entry point，只要它带多个插件类。

启用插件不需要 museloop 侧做任何配置 —— 装上并声明 entry point 就够了。

### 5. 构建系统

- 用 `hatchling` 作为构建后端，跟 museloop 的工具链保持一致。
- 目标 Python `>=3.11`。
- 把 `museloop` 声明为运行时依赖，这样 `MuseloopPlugin`、`hook` 和事件 dataclass 都能导入。
- 声明插件用到的所有外部库（例如 `httpx`、`aiohttp`、`python-dotenv`）。

最小的 `pyproject.toml`：

```toml
[build-system]
requires = ["hatchling"]
build-backend = "hatchling.build"

[project]
name = "my-museloop-plugin"
version = "0.1.0"
requires-python = ">=3.11"
dependencies = [
    "museloop",
    # ... your plugin's deps
]

[project.entry-points."museloop.plugins"]
my_plugin = "my_museloop_plugin.plugin:MyPlugin"
```

### 6. 配置

v1 里 museloop 不往插件注入配置。可选做法：

- **环境变量** —— 在 `setup()` 里用 `os.environ.get(...)` 读。必填变量缺失时抛
  `RuntimeError` 并带上清楚的信息，这样启动日志能直接指向配置错误。
- **`.env` 文件** —— 在 `setup()` 里用 `python-dotenv`
  （`load_dotenv(find_dotenv(usecwd=True))`）。进程级环境变量会覆盖 `.env` 里的值，
  这就是预期的优先级。
- **配置文件** —— 在 `setup()` 里加载任意路径；格式由你自己定。

如果插件会读环境变量，就随插件附一个 `env.template`，把每个变量、是否必填、默认值都写清楚。

### 7. 生命周期保证

- `setup()` 在服务端启动、插件类实例化之后，被 await 且仅 await 一次。
- `teardown()` 在服务端关闭时被 await 且仅 await 一次，只对 `setup()` 成功的插件执行。
- 没有热重载 —— 改了已安装的插件必须重启 `museloop-server`。
- 事件派发只发生在底层 museloop 操作**成功之后**（例如 `post_create_terminal` 在终端持久化
  之后才触发，不是在之前）。
- 目前没有 `pre_*` 钩子 —— 你没法从插件里否决或改写一个操作。

### 8. 派发语义

- 所有派发都是异步的 —— 钩子按事件顺序 await，但跨插件、插件内部都不保证顺序。
- 没有过滤 API —— 订阅某事件类型的所有钩子都会收到该类型的每个事件；需要过滤就在处理
  函数里做。
- 除了"每次成功派发调用一次"之外没有别的投递保证 —— 重试、缓冲和错误处理由插件自己负责。

## 分步实现

### 第 1 步：搭出包结构

按 §1 建目录。按 §5 填 `pyproject.toml`。`references/plugin-template.md` 里有可直接复制的
骨架。

### 第 2 步：实现插件类

在 `my_museloop_plugin/plugin.py` 里：

```python
from museloop.plugins import MuseloopPlugin, PostSendMessageEvent, hook


class MyPlugin(MuseloopPlugin):
    async def setup(self) -> None:
        # Read config, open clients. Raise on misconfiguration.
        ...

    async def teardown(self) -> None:
        # Close clients, flush buffers. Safe to call after failed setup.
        ...

    @hook("post_send_message")
    async def on_message(self, event: PostSendMessageEvent) -> None:
        ...
```

`teardown()` 要能扛住 `setup()` 部分失败 —— 访问资源前用 `hasattr` 或一个初始化标记挡一下。
参考 `examples/plugins/museloop-discord/museloop_discord/plugin.py` 里的写法。

### 第 3 步：挑事件、写处理函数

查 `references/hook-events.md` 拿到当前的事件目录、每个事件类型的字符串、对应的 dataclass
和可用字段。事件 dataclass 从 `museloop.plugins` 导入。

### 第 4 步：注册 entry point

按 §4 在 `pyproject.toml` 里加上 `[project.entry-points."museloop.plugins"]` 段。

### 第 5 步：装进 museloop 环境

插件必须能被运行 `museloop-server` 的同一个 Python 环境导入。

```bash
# Editable install into the museloop dev virtual environment
uv pip install -e ./my-museloop-plugin

# Or, if museloop was installed as a tool:
uv tool install --reinstall museloop \
    --with-editable ./my-museloop-plugin
```

### 第 6 步：验证插件能加载

重启 `museloop-server`，在启动日志里找下面任意一条：

- `Loaded museloop plugin: my_plugin` —— 成功。
- `Failed to load plugin 'my_plugin'` —— `setup()` 抛异常了；看同一条日志里的 traceback。
- `Plugin entry point 'my_plugin' is not a MuseloopPlugin subclass, skipping` —— entry point
  指错了。
- `No museloop plugins registered (museloop.plugins entry point group is empty)` —— entry point
  没声明，或者包没装进 museloop 所在的那个环境。

### 第 7 步：写单元测试

插件的单元测试很好写，因为事件 dataclass 都是零参可构造的：

```python
import pytest
from museloop.plugins import PostSendMessageEvent
from my_museloop_plugin.plugin import MyPlugin


@pytest.mark.asyncio
async def test_on_message_dispatches(monkeypatch):
    plugin = MyPlugin()
    await plugin.setup()
    await plugin.on_message(
        PostSendMessageEvent(
            sender="a",
            receiver="b",
            message="hi",
            orchestration_type="send_message",
        )
    )
    await plugin.teardown()
```

会发 HTTP 请求的插件用 `httpx.MockTransport`（见
`examples/plugins/museloop-discord/tests/test_plugin.py`），不要真连网络。断言副作用
（发出了请求、写了日志）—— 不要断言 museloop 侧的派发接线，那部分由 museloop 自己的
注册表测试覆盖。

## 安装与验证

改完代码后重新加载插件：

```bash
# Stop museloop-server, then reinstall if dependencies changed:
uv pip install -e ./my-museloop-plugin --force-reinstall --no-deps
# Then restart museloop-server.
```

如果启动日志里没出现 `Loaded museloop plugin:`，按这个清单排查：

- [ ] 包是不是装在跑 `museloop-server` 的那个 venv 里？（`uv pip list | grep my-museloop-plugin`）
- [ ] `pyproject.toml` 里有没有 `[project.entry-points."museloop.plugins"]`？
- [ ] entry point 的值是不是指向一个真正的 `MuseloopPlugin` 子类？
  （`python -c "from my_museloop_plugin.plugin import MyPlugin; print(MyPlugin.__mro__)"`）
- [ ] `setup()` 抛异常了吗？看 `museloop-server` 日志里有没有 `Failed to load plugin` 警告。
- [ ] 如果用了 `.env`，它是不是在启动 `museloop-server` 的目录（或其父目录）里？

## 文件清单

插件完成之后，逐项确认：

- [ ] `pyproject.toml` —— `hatchling` 构建后端、`museloop` 依赖、`museloop.plugins` entry point
- [ ] `my_museloop_plugin/__init__.py` —— 存在（可以为空）
- [ ] `my_museloop_plugin/plugin.py` —— `MuseloopPlugin` 子类，能零参构造，至少有一个
  `@hook` 装饰的异步方法
- [ ] `env.template` —— 如果读了环境变量
- [ ] `tests/test_plugin.py` —— setup/teardown 的正常路径和失败路径；每个钩子方法至少一个测试
- [ ] `README.md` —— 安装命令、配置变量、排障
- [ ] 插件能装上，并且在 `museloop-server` 启动日志里出现 `Loaded museloop plugin:`

## 参考

- `references/hook-events.md` —— 支持的事件类型全目录、它们的字符串标识和事件 dataclass 字段。
- `references/plugin-template.md` —— 带注释的最小插件骨架。
- `examples/plugins/museloop-discord/` —— 完整的参考插件（webhook 转发，带 `.env` 配置、
  HTTP 客户端生命周期、单元测试）。
- `docs/feat-plugin-hooks-design.md` —— 插件系统的完整设计文档。
