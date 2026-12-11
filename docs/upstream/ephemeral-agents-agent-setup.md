# 配置临时 agent 与决策器：一份 agent 可照着走的操作手册

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

本页针对的是你让 agent「打开临时 agent 并帮我把决策器配好」的场景。写法上让 agent 能一步步照做，同时也足够直白，你可以边读边看 agent 在干什么。

**为什么要写手册。** 这套配置出错的方式大多是无声的：

- 决策器被装进了与 `museloop-server` 不同的 Python 环境，于是它永远加载不上；
- 之后某次 museloop 升级又悄悄把决策器去掉了；
- 某个 provider 缺了某个模型档位，于是所有 helper 对所有 provider 都被拒绝；
- agent 自己的 MCP 连接比这次改动更旧，于是新工具一直不出现，也没有任何提示说明原因。

下面每一步都以一次检查收尾，所以失败会暴露在那一步，而不是三步之后。

临时 agent 与决策分别是什么，见[临时 agent](ephemeral-agents.md)与[启动决策](decisions.md)。本页只讲怎么把它们配置起来。

## 开始之前

- **临时 agent 是实验性功能。** 请把[临时 agent](ephemeral-agents.md)里当前的警告读给用户听，并在第 4 步之前拿到他们明确的同意。
- **示例用的是 Jev**，一个来自 TypeSafe 的托管决策器。它的包名是 `museloop-decider-jev`，注册的决策器名是 `jev`。museloop 不捆绑也不背书任何决策器；其他任何决策器包都以同样的方式工作，只是各自有自己的名字、密钥和同意步骤。
- **这个包还没发布。** 已发布版本的进展在 #1182 里跟踪。在那之前，用户必须给你他们手上已有的源码：一个 git URL、一个本地检出目录或一个 wheel。如果他们没有，就停下。绝不猜源码，也绝不要从 PyPI 装一个裸的 `jev`：那个名字属于另一个毫不相关的项目。
- **你需要一个包含本手册所用决策命令的 museloop 构建。** 从 git 装 `main` 就有。PyPI 2.5.4 有一个早期的决策平台，含 `status`、`set`、`tier`、`table`、`exclude`、`tune`、`list` 和 `purge`，但缺 `enable`、`disable`、`show`、`off` 以及 `installed_deciders` 这个 status 键。第 2 步的探针会卡住那个构建，尽管 git 安装可能打印出同一个版本号。
- **macOS 或 Linux。** 在 Windows 上，停下并询问。

### 给 agent 的规则

1. **在第一个失败的检查处停下**，并报告给用户。不要越过一次拒绝去猜。
2. **在下列动作之前必须拿到用户明确的同意**：往 museloop-server 的环境里安装（第 3 步）、写 `settings.json`（第 4、7、8、9 步）、重启共享服务端（第 6 步）。重启会影响每一个活着的会话，不只是你自己的。
3. **同意权属于用户，不属于你。** 绝不代跑同意命令，绝不在它的提示里输入，绝不录入 API key。把确切的命令交给用户（第 5 步）。
4. **绝不打印密钥。** 绝不裸跑 `env` 或 `printenv`，绝不 echo 某个值，绝不 `cat` 存着密钥的文件。只报告变量*名*。
5. 只用本页或用户给出的确切包名 `museloop-decider-jev`，绝不用你听来的简称。

如果你的 shell 在命令之间会丢变量，那么后续每条命令都以 `MUSELOOP_PY='<第 2 步得到的路径>';` 开头，或者直接粘贴字面路径。

## 步骤一览

1. 备份 `settings.json`。
2. 前置检查：找到服务端用的 Python，并检查构建版本。
3. 把决策器装进那个 Python。
4. 打开 helper 并填好档位表。
5. 把密钥与同意步骤交给用户。
6. 重启服务端并重连你的 MCP。
7. 以 shadow 模式观察。
8. 打开开关并跑一次冒烟测试。
9. 需要时回滚。

## 1. 备份 `settings.json`

```bash
SETTINGS="$(museloop config path)"
if [ -f "$SETTINGS" ]; then cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"; else echo "no settings.json yet: nothing to back up"; fi
```

把备份路径留到第 9 步用。全新安装时没有这个文件，所以之后所谓「恢复备份」，实际是删除本次配置创建出来的 `settings.json`。等用户确认配置完成后，删掉 `.bak.*` 副本：它们只是一个仅运维可见文件的普通副本。

## 2. 前置检查

**找到正在运行的 `museloop-server` 真正使用的 Python 解释器。** 后面每一项检查都要在它里面跑，而不是在某条猜出来的路径里，也不是在你自己的虚拟环境里。从监听 museloop 端口的那个进程里取。只读它的命令行，绝不读它的环境：

```bash
PORT="${MUSELOOP_API_PORT:-9889}"
PID="$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -t | head -n 1)"
if [ -n "$PID" ]; then
  ps -o args= -p "$PID"   # e.g. /path/to/venv/bin/python3 /path/to/museloop-server
  MUSELOOP_PY="$(ps -o args= -p "$PID" | awk '{print $1}')"
  "$MUSELOOP_PY" -c 'import museloop' 2>/dev/null ||   # e.g. a macOS framework Python
    MUSELOOP_PY="$(head -n 1 "$(ps -o args= -p "$PID" | awk '{print $2}')" | sed 's/^#! *//')"
elif curl -sf "http://127.0.0.1:${PORT}/health" >/dev/null; then
  echo "/health answers but lsof sees no listener: the server may run as another user: stop and ask"
else
  echo "no museloop-server on port $PORT: using the uv tool path, unconfirmed"
  MUSELOOP_PY="$(uv tool dir)/museloop/bin/python3"
fi
"$MUSELOOP_PY" -c 'import sys, museloop as c; print(sys.prefix); print(c.__file__)'
readlink -f "$(command -v museloop)"; readlink -f "$(dirname "$MUSELOOP_PY")/museloop"
```

你应当看到：导入成功，并且最后一行把同一个路径打印了两次。这意味着你 `PATH` 上的 `museloop` 就是那个服务端自带的 CLI。如果路径不同，或者某个路径里有空格（`awk` 会把它截断），就停下并询问。如果根本没有服务端在跑，就告诉用户：这条路径在第 6 步确认之前只是一个猜测。

**检查构建是否带决策平台。** 版本号说明不了问题，所以要探一探本手册用到的命令：

```bash
museloop decisions --help            # exit 0; the list includes enable, disable and off
museloop decisions enable --help     # exit 0: the consent command exists
museloop decisions off --help        # exit 0: the global stop exists
museloop decisions set --help        # exit 0; the usage names model.route and effort.route
museloop decisions status            # exit 0; JSON with an "installed_deciders" key
```

只要其中任何一条失败、打印「No such command」，或者 JSON 里没有 `installed_deciders` 键，这个构建就太旧了。报告并停下。怎么处理由用户决定，例如从 git 装 `main`。

**搞清楚服务端是怎么启动的：**前台终端、后台进程、`launchd` 还是容器。上面那行 `ps` 有帮助。第 6 步要重启它，而 museloop 不会替你启动一个。如果不明显，就问用户。

## 3. 把决策器装进服务端的 Python

这个包必须落在 **`museloop-server` 所运行的同一个环境**里。下面两种安装方式只适用于该环境就是 museloop 的 `uv tool` 环境这一常见情形：

```bash
[ "$("$MUSELOOP_PY" -c 'import sys; print(sys.prefix)')" = "$(uv tool dir)/museloop" ] \
  && echo "uv tool venv: patterns A/B apply" || echo "NOT the uv tool venv: stop and ask the user"
"$MUSELOOP_PY" - "$(uv tool dir)/museloop/uv-receipt.toml" <<'EOF'
import re, sys, tomllib
with open(sys.argv[1], "rb") as f:
    requirements = tomllib.load(f)["tool"]["requirements"]
for entry in requirements:  # print only the requirements, with any user:password@ in a URL hidden
    print({k: re.sub(r"//[^/@]*@", "//<redacted>@", v) if isinstance(v, str) else v
           for k, v in entry.items()})
EOF
```

这会打印 uv 安装收据里的每一行依赖，例如
`{'name': 'museloop', 'git': 'https://github.com/musey168/museloop.git'}`。
不要 `cat` 这份收据：源码 URL 里可能带着凭据。如果任何一行出现 `<redacted>`，就停下：用户必须自己执行方式 A 的重装，因为你没法复制那个源码。

如果是别的环境（源码检出目录的 `.venv`、pipx、普通 venv），就问用户它是怎么管理的，并且只按他们说的方式安装。

**永远把包名和它的源码一起写出来**，即 `"museloop-decider-jev @ <source>"`。这样一旦源码其实是另一个包，uv 就会拒绝安装（`Package metadata name … does not match given name …`；对 wheel 则是 `Requested package name … does not match … in the distribution filename`）。例如：
`"museloop-decider-jev @ git+https://<host>/<repo>.git"` 或 `"museloop-decider-jev @ /path/to/checkout"`。
等这个包上到 PyPI 之后，裸写 `"museloop-decider-jev"` 就行。

和用户一起挑一种方式：

| 方式 | 命令 | 能扛住 museloop 升级吗？ | 会动到 museloop 本身吗？ |
| --- | --- | --- | --- |
| A：把决策器一起装进这个工具 | `uv tool install <museloop source> <each existing extra> --with "museloop-decider-jev @ <source>" --reinstall` | 对 Git 安装和未固定版本的 PyPI 安装，`museloop update` 会保留已记录的 extra。固定版本的 PyPI 安装也会保留，除了下面列出的例外；本地安装则会打印重装指引。 | 会：museloop 被重装，可能因此跳到更新的版本 |
| B：把它加进该工具的环境 | `uv pip install --python "$MUSELOOP_PY" "museloop-decider-jev @ <source>"` | **不能。** 收据从不记录它，于是任何 museloop 升级都会悄悄把它丢掉 | 不是 museloop 自己的包，但它可能改动 museloop 共用的依赖（比如 `httpx`）。先用 `--dry-run` 跑一遍，把变更展示给用户 |

**方式 A 要从收据里抄下源码和 extra。** `requirements` 里的 `museloop` 那一条给出 `<museloop source>`：

| 收据里 `museloop` 的条目 | `<museloop source>` |
| --- | --- |
| `git = "<url>"` | `"git+<url>"` |
| `git = "<url>?rev=<ref>"`（uv 会用这种方式记录被固定的 commit、tag 或分支） | `"git+<url>@<ref>"`。**不要把 `?rev=` 再传回给 uv：** 它会悄悄忽略它，装上最新的 commit 并丢掉这个固定 |
| `git = "<url>?<其他任何东西>"` | 停下并询问用户 |
| `editable = "<path>"` | `--editable "<path>"`。不加 `--editable`，uv 会做一份静态拷贝，之后对检出目录的修改就不再能传导到 museloop |
| `directory = "<path>"` 或 `path = "<path>"` | `"<path>"` |
| `specifier = "<spec>"` | `"museloop<spec>"` |
| 只有 `name` | `museloop` |
| 其他任何形式（extra、marker 等） | 停下并询问用户 |

`--with` 是*替换*收据里的 extra 包，而不是追加。把其余每一条都按它自己的形式重复一遍（`--with "<name><spec>"`、`--with "git+<url>"`、`--with "<path>"` 或 `--with-editable "<path>"`），然后再加上决策器。之后重新跑一遍上面那段收据检查。museloop 那一条必须保持同样的字段（`editable` 还是 `editable`），而且之前每一条都还在。

**验证决策器在服务端的 Python 里能加载：**

```bash
"$MUSELOOP_PY" -c "
from importlib.metadata import entry_points
print([e.name for e in entry_points(group='museloop.deciders')])
"
grep -q '"museloop-decider-jev"' "$(uv tool dir)/museloop/uv-receipt.toml" \
  && echo "recorded" || echo "NOT recorded"
```

你应当看到：`['fixed_table', 'jev']`。`fixed_table` 是 museloop 内置的决策器。然后，方式 A 之后是 `recorded`，方式 B 之后是 `NOT recorded`。如果 `jev` 不见了，说明包装进了错误的环境。

**告诉用户升级方面的行为。** 上面这项检查说明决策器*现在*能加载，以及收据是否记录了它。升级行为取决于源码：

- Git 安装上的 `museloop update` 会执行 `uv tool upgrade museloop --reinstall`。它复用已记录的 Git ref，并保留方式 A 记录的决策器；
- 固定版本的 PyPI 安装上的 `museloop update`（收据里带 `specifier` 的条目）会执行 `uv tool install "museloop[<extras>]@latest" --upgrade`，并把每个已记录的 `name<spec>`、wheel `path` 与 `directory` 条目用 `--with` 传回去，因此这样记录的决策器会保留。当某条目是 git 或 URL 源码、是 editable、或带 marker（上面 `"museloop-decider-jev @ git+…"` 那种形式会被记成 git），或某个已记录的 wheel / directory 已不存在，或收据在 `[tool.options]` 下设置了某个 index 而又带着任何决策器时（因为 uv 会在没有那个 index 的情况下解析它或 wheel / directory 决策器所需的包），它会在改动任何东西之前停下，打印收据路径以及一条手动收尾的命令。未固定版本的 PyPI 安装会执行 `uv tool upgrade`，它会保留已记录的决策器；
- 在本地安装上，`museloop update` 什么也不改，只打印一条不带 `--with` 的重装命令；
- 走方式 B 之后，任何升级都会把它移除。

所以用户（或经用户同意的你）必须在**任何** museloop 升级或重装之后重跑上面那项检查，若 `jev` 不见就重装决策器，然后重启服务端。在本地安装上或走方式 B 之后丢失它，是当前 museloop 的一个限制。

## 4. 打开 helper 并填好档位表

两部分都要写 `settings.json`，所以先拿到用户同意。

**helper 设置。** `museloop config set` 会写 `ephemeral` 块里的键，并保留文件的其余部分：

```bash
museloop config set ephemeral.enabled true
museloop config set ephemeral.allowed_providers '["claude_code","codex"]'
museloop config set ephemeral.min_tier small
museloop config set ephemeral.max_tier large
museloop config set ephemeral.default_tier medium
```

每行都会打印它存下的值。只列出用户真正想要的 provider。每个键及其默认值见[运维设置](ephemeral-agents.md#操作员设置)。
`museloop config set` 不校验这些键，拼错的键会被存下来然后被忽略。下面的加载器检查能同时抓到这两个问题。

**档位表。** 每个尺寸、针对每个允许的 provider，都映射到一个真实的模型 id：

```bash
museloop decisions tier claude_code small  <small-model-id>
museloop decisions tier claude_code medium <medium-model-id>
museloop decisions tier claude_code large  <large-model-id>
museloop decisions tier codex small  <small-model-id>
museloop decisions tier codex medium <medium-model-id>
museloop decisions tier codex large  <large-model-id>
```

向用户要模型 id。它们取决于这个 museloop 用的登录身份，所以绝不要从别的账号或示例里照抄。Codex 的登录有时需要带限定的 id，例如 `global.openai.<name>`。`tier` 会用「invalid provider, tier or model」拒绝未知 provider 或格式错误的模型 id，用用法错误（`Invalid value`）拒绝未知档位。一个看起来合法但其实错的 id，只会在后面 helper 启动时才失败。要移除某个映射，用 `museloop decisions tier <provider> <tier> --unset`。

**陷阱。** 从 `min_tier` 到 `max_tier` 的每个档位，加上 `default_tier`，都必须为**每一个**允许的 provider 建好映射。缺一个，就会对每个 provider 都拒绝所有 helper。

**用 museloop 自己的加载器检查两部分**，在服务端的 Python 里跑：

```bash
"$MUSELOOP_PY" -c "
from museloop.services.ephemeral_service import read_settings, validate_block, EphemeralPolicyError
try:
    block = read_settings()
    validate_block(block)
    print('OK')
    print('unknown keys (ignored):', block['_unknown_keys'])
except EphemeralPolicyError as e:
    print('rule:', e.rule, '| detail:', e.detail)
"
```

你应当看到：`OK`，接着 `unknown keys (ignored): []`。

- `rule: policy_config_error:model_tiers | detail: model_tiers.codex.medium is not mapped (required by policy)` 会点名确切的缺口。把它映射上，再跑一次检查。
- 未知的键列表非空（比如 `['enabeld']`）说明键名拼错了。改对名字。
- 如果怎么都过不了检查，就恢复第 1 步的备份，别把文件留在坏掉的状态。

要看整张表，跑
`museloop decisions status | "$MUSELOOP_PY" -c "import json,sys; print(json.dumps(json.load(sys.stdin)['model_tiers'], indent=2))"`。

## 5. 把密钥与同意步骤交给用户

**这些是用户的步骤。不要代跑，也不要往里输入。** 同意命令需要一个交互式终端，这样任何 agent 都无法代劳。

把下面这段交给用户，让他在自己的终端里跑：

```bash
museloop-decider-jev key set          # hidden prompt: paste the TypeSafe API key there, never on a command line
museloop-decider-jev key check --auth # should end with {"status": 200, "alias_listed": true}
museloop decisions enable jev         # shows what Jev sends and where; type api.typesafe.ai to agree
```

**方式 A 和方式 B 都要**把上面代码块中每个裸的 `museloop-decider-jev` 换成完整路径
`"$(dirname "$MUSELOOP_PY")/museloop-decider-jev"`。uv 只会为主包的可执行文件建链接，所以两种方式都不会把决策器的可执行文件放进 `PATH`。`enable` 的结尾是：

```text
Consent granted; effective states:
{"effort.route": "off", "model.route": "shadow", "provider.route": "off", "task.features": "off"}
```

具体的点位列表可能随 museloop 版本增长；关键在于 `"model.route": "shadow"`。

**你可以自己检查的。** 这两条命令只读状态，不会显示密钥：

```bash
"$(dirname "$MUSELOOP_PY")/museloop-decider-jev" key check   # shape only: present, length and so on; never the value
museloop decisions show jev                              # Jev's disclosure and status, no secrets
```

换成别的决策器，就用那个包自己的 key-check 与 status 命令。不要猜环境变量名，也不要用 `museloop env list`：它会打印值。Jev 自己的 README 才是其密钥、同意与吊销命令的权威。

一个决策器的密钥可能按操作系统用户存一份，因而被这台机器上所有 museloop 安装共享；Jev 当前版本就是这样。agent 绝不执行 `key set`、`key delete` 或 `key check --auth` —— 这些永远是用户的步骤。遇到第二个安装时，先跑 `"$(dirname "$MUSELOOP_PY")/museloop-decider-jev" key check`（就是上面那个检查）；如果它报告密钥已存在，就告诉用户可以跳过 `key set`。查一下该决策器的 README，看它把密钥放在哪。

## 6. 重启服务端并重连你的 MCP

`museloop-server` 只在启动时查找决策器。拿到用户同意后，按第 2 步找到的启动方式重启它：

- 前台终端：Ctrl-C，然后重新启动；
- 后台进程：停掉它，然后重新启动；
- `launchd`：`launchctl kickstart -k gui/$(id -u)/<label>`，label 由用户提供（`-k` 会先停掉正在运行的实例；不加 `-k`，kickstart 会放着正在跑的作业不管）。

按端口找进程，绝不要靠匹配命令行文本：你自己的 shell 也可能匹配到那段文本。然后检查重启结果。下面的代码块会等服务端，每秒试一次：没有监听时大约 30 s；有服务端接受连接却始终不回答时，最多约 90 s。

```bash
PORT="${MUSELOOP_API_PORT:-9889}"
UP=""
for i in $(seq 1 30); do
  if curl -sf --max-time 2 "http://127.0.0.1:${PORT}/health" >/dev/null; then UP=1; break; fi
  sleep 1
done
if [ -n "$UP" ]; then
  echo "server answers"
  PID="$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -t | head -n 1)"
  ps -o pid,lstart,etime -p "$PID"                   # the start time must be after your install
  ps -o args= -p "$PID"                              # must match the ps line you saw in step 2
  "$(dirname "$MUSELOOP_PY")/museloop" decisions status | "$MUSELOOP_PY" -c "import json,sys; print([d['name'] for d in json.load(sys.stdin)['installed_deciders']])"
else
  echo "no answer on port $PORT after 30 tries: stop and report"
fi
```

如果打印 `no answer`，说明重启失败：停下并报告给用户。

那行 `ps` 必须与第 2 步的命令相同，也就是说服务端仍在跑你装进去的那个 Python。要拿它与第 2 步的 `ps` 行对比，而不是与 `"$MUSELOOP_PY"` 对比：当第 2 步走了 shebang 回退时，即使重启成功两者也不同。最后那个列表里必须有 `jev`。
服务端日志里那行 `points=model.route=shadow:jev` 不是证据：它显示的是绑定关系，而无论包有没有加载，这行读起来都一样。真正的证据在第 7 步。

**你自己的 MCP 连接不会自动刷新。** 只有当 MCP 进程启动时 `ephemeral.enabled` 已经是 true，museloop 的 MCP server 才会提供 `create_ephemeral_agent`。在 Claude Code 里执行 `/mcp` 并重连 museloop server。在其他 provider 里，重启 agent 的终端。继续之前先确认 `create_ephemeral_agent` 出现在你的工具列表里。

## 7. 以 shadow 模式观察

在 **shadow** 下，`model.route` 会为每个以 `auto` 启动的 helper、以及每次委派给未指定模型的已安装 profile，向决策器发问。两者都会把脱敏后的任务消息发给决策器。museloop 会记录回答，但 helper 仍跑在 `default_tier` 上，已安装的 profile 也保持原有模型。Jev 的同意已经把 `model.route` 放到那里了。
用 `museloop decisions exclude --add <profile>` 可以让某个已安装 profile 保持自己的模型，并跳过它的 `model.route` 调用与记录。这会写设置，所以先拿到用户同意。如果用户想要，也把 effort 路由绑定上（同样是写设置）：

```bash
museloop decisions set model.route shadow --decider jev
museloop decisions set effort.route shadow --decider jev
```

让用户的工作创建几个 `model_tier: "auto"` 的 helper，**并给每一个分派或移交一个任务**（仅仅创建不会留下记录），然后读取记录：

```bash
museloop decisions list --point model.route --limit 10
```

你应当看到：每条记录都有 `outcome: "shadow"` 且没有 `reason`。在 shadow 下，assign 与 handoff 的结果不带说明，这是正常的。

- 只要出现一条 `decider_unavailable`，就说明服务端没能加载决策器。回到第 3 步和第 6 步。
- `timeout`、`error`、`invalid_answer` 或 `no_answer` 在不止一个任务上重复出现，就需要先查一查再打开开关。`museloop decisions show jev` 会点名原因，例如缺少密钥或缺少同意。
- 带 `out_of_scope` 的 `fallback` 来自脚本工作流步骤，决策器从不为这类步骤定档。这里忽略它。

## 8. 打开开关并跑一次冒烟测试

在 **on** 模式下，`model.route` 覆盖每个以 `auto` 启动的 helper，以及每次委派给未指定模型的已安装 profile。这些委派可能会跑在另一个模型上：已安装 profile 的模型只是兜底，可能被覆盖。打开之前要告诉用户这一点。用 `museloop decisions exclude --add <profile>` 可以让某个 profile 保持自己的模型（这是写设置，先拿到用户同意）。

用户同意后，打开开关：

```bash
museloop decisions set model.route on --decider jev
museloop decisions set effort.route on --decider jev   # only if they want effort routing
```

然后用 `create_ephemeral_agent`（或 `POST /ephemeral-agents`）创建三个 helper，全都带 `model_tier: "auto"`（如果 effort 路由开着，也带 `effort: "auto"`）：一个小任务、一个中任务、一个大任务。**给每一个都分派或移交一个真实任务**，因为说明落在 assign 或 handoff 上，而不是 create 上。在两个地方读结果：

1. **委派结果里的说明**，或 `X-museloop-Decision` 响应头。例如
   `ran on haiku (auto: small 1.00)` 或 `ran on model-default (auto: fallback, unsure)`。各种形态都列在[委派结果](decisions.md#委派结果)里。
2. **记录**，用 `museloop decisions list --point model.route --limit 10`。`outcome` 应该是
   `applied`、`capped` 或 `fallback`；如果是 fallback，就读 `reason`。

在边界任务上出现带 `low_confidence` 的 `fallback` 是正常的：置信度低于 0.7 阈值。不正常的是在不止一个任务上出现 `timeout`、`error` 或 `decider_unavailable`。在宣布配置完成之前两个地方都要读：说明可能看着没问题，而决策器却每次都回退。

**要告诉用户的 provider 注意事项：**

- **Codex** 的模型 id 取决于登录身份。对 Codex helper 来说工具列表只是建议性的（它们带 shell 运行），而 Claude Code 与 Kiro v3 会强制执行。
- **Kiro v3** 会用 `kiro_v3_unsupported_version` 拒绝不受支持的 `kiro-cli` 版本，用 `kiro_v3_unverified_version` 拒绝待定、未验证的版本；创建方 agent 会收到具体的规则和补救办法。遇到不支持的拒绝就换成受支持的版本，遇到未验证的拒绝就换成已验证的版本。哪些版本已验证或待定只在[受支持的 kiro-cli 版本](kiro-cli.md#支持的-kiro-cli-版本)里列出。待定版本默认被拒绝，只有运维人员能用 `kiro.v3_allow_unverified_versions` 放行。较旧的
  museloop 构建只返回一个笼统的 `unexpected_failure`，真实原因只在服务端日志里。

## 9. 回滚

以下每一步都会写设置或重启服务端，所以先拿到用户同意。

1. 一次性停掉所有点位。这会等待在途的决策器调用：
   ```bash
   museloop decisions off
   ```
   它会一直生效，直到某个点位被重新设置。
2. 把 `settings.json` 恢复原状。在服务端停着的情况下，恢复第 1 步的备份；如果第 1 步没找到文件，就删掉本次配置创建出来的 `settings.json`：
   ```bash
   SETTINGS="$(museloop config path)"
   ls "$SETTINGS".bak.*                           # pick the one step 1 made
   cp "$SETTINGS.bak.<timestamp>" "$SETTINGS"     # or, if there was no backup: rm "$SETTINGS"
   ```
   如果用户想保留之后那些无关的设置改动，就只撤销本次配置涉及的键：
   `museloop config set ephemeral.enabled false`，然后对本次添加的每个映射执行
   `museloop decisions tier <provider> <tier> --unset`。
3. 重新启动服务端（按第 6 步的检查），并告诉其他已连接的 agent：在他们重连 MCP 之前，他们仍会看到 `create_ephemeral_agent`。

这些是**用户的**步骤：

- 吊销同意，用 `museloop decisions disable jev`；
- 删除密钥，用 `museloop-decider-jev key delete` —— 先告诉用户，这会移除这台机器上**每一个** museloop 安装的密钥（密钥按操作系统用户共享），而不只是这一个；
- 卸载这个包：再跑一次方式 A 但不带决策器的 `--with`，或方式 B 用 `uv pip uninstall --python "$MUSELOOP_PY" museloop-decider-jev`。

等用户不再需要时，删掉 `settings.json.bak.*` 文件。

## 症状 → 处理办法

| 症状 | 可能原因 | 处理办法 |
| --- | --- | --- |
| `museloop decisions` 报「No such command」，或 `enable`/`off` 不存在 | 构建缺少本手册需要的命令；PyPI 2.5.4 那个早期版本没有同意与停止命令 | 停下。让用户装一个带这些命令的构建，例如从 git 装 `main` |
| uv 报 `Package metadata name … does not match given name`，或 `Requested package name … does not match … in the distribution filename` | 源码不是你指名的那个包 | 停下，向用户要正确的源码 |
| 入口点列表里没有 `jev` | 它被装进了另一个 Python | 重跑第 2 步，然后用 `--python "$MUSELOOP_PY"` 重装 |
| 昨天还好好的，现在每次启动都以 `decider_unavailable` 回退 | 某次 museloop 升级重建了工具并丢掉了决策器 | 重跑第 3 步的检查并重装，然后重启 |
| 每次创建都以 `policy_config_error:model_tiers` 失败 | 某个允许的 provider 缺了一个档位（detail 会点名） | 补上那个档位，再重跑第 4 步的加载器检查 |
| 某项 `ephemeral.*` 改动似乎毫无作用 | 键名拼错了，而 museloop 会忽略它 | 第 4 步的加载器检查会列出未知键；改对名字 |
| 你的工具里没有 `create_ephemeral_agent` | 你的 MCP 连接比 `ephemeral.enabled: true` 更旧 | 在 Claude Code 里 `/mcp` → 重连，或重启你的终端 |
| `museloop decisions enable jev` 说需要交互式终端 | 是某个 agent 跑了它 | 正确做法：把命令交给用户（第 5 步） |
| shadow 记录显示 `no_answer` | 还没有同意，或还没有密钥 | `museloop decisions show jev` 会点名是哪一样；由用户修复（第 5 步） |
| Kiro helper 启动被 `kiro_v3_unsupported_version` 或 `kiro_v3_unverified_version` 拒绝 | 它的版本不受支持，或尚未通过运维验证 | 按拒绝信息里的补救办法办；对待定版本，改用已验证版本或请运维放行（第 8 步） |
| 中等任务以 `low_confidence` 回退 | 置信度低于 0.7 | 正常。只在明确的任务上也反复出现时才去查 |

## 常见问题

**agent 能把整件事做完吗？** 除了密钥与同意（第 5 步，要用户在自己的终端里做），以及安装、写设置、重启之前的那些同意，其余都能。

**我非要用 Jev 吗？** 不用。任何注册了 `museloop.deciders` 入口点的包都行。换成它自己的包名、决策器名以及它自己的密钥与同意命令即可。

**shadow 有什么开销？** 有：`model.route` 会为每个以 `auto` 启动的 helper、以及每次委派给未指定模型的已安装 profile，向决策器发问。两者都会把脱敏后的任务消息发出去，哪怕答案并不会被应用。这就是先看一眼它选了什么的代价。用 `museloop decisions exclude --add <profile>` 可以让已安装的 profile 保持自己的模型并跳过这些调用（这是写设置，先拿到用户同意）。

**Jev 会收到什么？** `museloop decisions show jev` 会打印完整的信息披露，那正是用户所同意的内容。每次委派，对每个处于 shadow 或 on 的点位，都会向 TypeSafe（`api.typesafe.ai`，美国托管）发一个请求。它携带：

- 委派的任务消息，已经过 museloop 的密钥脱敏；
- 对 helper 而言是它的用途和创建者写的描述（已脱敏）；对普通委派而言是目标 profile 的名字和它的描述（已脱敏）；
- 固定的问题措辞和模型别名；
- 用户的 API key、他们的 IP 地址，以及一个标明包名的 User-Agent。

它不会发送 helper 的简报、profile 的角色、provider、工作目录、文件内容、终端 / 会话 / 请求 id，也不会发送决策记录。脱敏是一份模式清单，不是保证；除非用户有零留存协议，否则 TypeSafe 会保留这些数据。
