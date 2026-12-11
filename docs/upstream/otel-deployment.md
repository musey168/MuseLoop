# OpenTelemetry Collector 部署对照表

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 从 [`museloop.telemetry`](../../src/museloop/telemetry/) 发出 OTel span 和指标。
遥测**默认关闭**。打开它需要两件事：把 `otel` extra 装进 `museloop-server` 的 Python
（见[安装 `otel` extra](#安装-otel-extra)），以及在服务器环境里设置
`OTEL_SDK_DISABLED=false`。一旦打开，SDK 会遵循标准的 OTel 环境变量，所以任何支持
OTLP/gRPC 或 OTLP/HTTP（protobuf）的采集器都能用，不需要改代码。

本页记录受支持的传输方式与鉴权模式，并给出常见后端的可复制粘贴配方。

---

## 安装 `otel` extra

默认安装不包含 OpenTelemetry SDK。`pyproject.toml` 里的 `otel` extra 会加上
`opentelemetry-api`、`opentelemetry-sdk`、
`opentelemetry-exporter-otlp-proto-grpc` 和
`opentelemetry-exporter-otlp-proto-http`。没有它的话，设置
`OTEL_SDK_DISABLED=false` 不会有任何效果：`museloop-server` 会记录
`OTEL_SDK_DISABLED=false but the OpenTelemetry SDK is not installed; telemetry stays off.`
并在无遥测的情况下运行。

在 HTTP exporter 加入 extra 之前做的安装，只有前面三个包。gRPC 导出仍然可用，但如果
要求 `http/protobuf`，`museloop-server` 会记录一条警告，说 OTLP http/protobuf exporter
（`opentelemetry-exporter-otlp-proto-http`）没有安装。如果指标要求它，指标保持关闭，
链路追踪继续；如果链路追踪要求它，遥测整体保持关闭，连 gRPC 指标一起。按下面的方式
重新安装 extra 即可修复。

如果 `museloop-server` 跑在 museloop 的 uv tool 环境里（它的 Python 的 `sys.prefix`
等于 `$(uv tool dir)/museloop`），就要带着 extra 重新安装该 tool，同时保留 uv 安装
收据 `$(uv tool dir)/museloop/uv-receipt.toml` 里记录的源和任何版本约束或 Git ref。
下面的命令给的是未固定版本的示例；如果当初固定了版本，请替换成对应的源，并加上你
记录的约束或 ref：

```bash
# Git install (the README's install command):
uv tool install "museloop[otel] @ git+https://github.com/musey168/museloop.git@main" --reinstall

# PyPI install:
uv tool install "museloop[otel]" --reinstall
```

用 `@main` 这种会移动的 ref 或未固定的 PyPI 源时，这次重装还可能顺带升级 museloop；
用收据里记录的提交或版本来避免这一点。重装之后，收据里会记上这个 extra。

1. 这会替换 uv 为该安装记录的内容。按
   [收据到 uv 的对照表](ephemeral-agents-agent-setup.md#3-把决策器装进服务端的-python)
   保留记录的 museloop 源（包括版本约束或 Git ref）以及每个 `--with` 包。该表说，
   如果 museloop 那一条已经列了 extras，就**停下来问用户**；它的几种源形式都不保留
   extras。不要把收据里的 `?rev=` Git ref 直接传给 uv；按表里那样转换成 `@<ref>`。
2. 如果收据在 `[tool.options]` 下有索引设置（uv 记录的包索引选项），就**停下来**：
   这些示例不携带那些设置。只有当你能够传上对应的 uv 索引参数、并确认每个 `--with`
   包的来源之后才重装；否则一个私有包可能会从默认索引解析出来。
3. 在当前的 `museloop update` 里，Git 和未固定版本的 PyPI tool 升级会复用收据；固定
   版本的 PyPI 更新会把记录的 extras 带进它的新依赖，或者在无法保留安装时于 uv 运行
   之前停下。更新之后再检查一遍，尤其是从较老的 museloop 版本升级上来时（见
   [更新 museloop](updating.md)）。

检查 SDK 能否在 uv tool 的 Python 里导入，然后重启 `museloop-server`：

```bash
"$(uv tool dir)/museloop/bin/python" -c "import opentelemetry.sdk, opentelemetry.exporter.otlp.proto.grpc, opentelemetry.exporter.otlp.proto.http; print('ok')"
```

这项检查不覆盖用另一个 Python 运行的服务器。pip 安装的话，在服务器的 Python 环境里
执行 `pip install 'museloop[otel]'`；源码检出的话，在你原本同步用的参数里加上
`--extra otel`（比如 `--all-extras`），或者执行 `uv sync --inexact --extra otel`
以保留其他已安装的包。重启前用该服务器的 Python 验证导入。

---

## 传输方式 × 鉴权对照表

|                   | gRPC（`:4317`）                    | HTTP/protobuf（`:4318`）               | HTTP/JSON                              |
|-------------------|-----------------------------------|---------------------------------------|----------------------------------------|
| **mTLS**          | `OTEL_EXPORTER_OTLP_PROTOCOL=grpc` + `OTEL_EXPORTER_OTLP_CERTIFICATE` + `OTEL_EXPORTER_OTLP_CLIENT_KEY` + `OTEL_EXPORTER_OTLP_CLIENT_CERTIFICATE` | `OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf` + 上面那些证书环境变量 | 不支持（见下文） |
| **Bearer token**  | `OTEL_EXPORTER_OTLP_HEADERS=authorization=Bearer ...` | `OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf` + 同样的 headers | 不支持（见下文） |
| **无鉴权（开发）** | 默认——endpoint 默认为 `http://localhost:4317` | `OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf` + endpoint `http://localhost:4318` | 不支持（见下文） |

museloop 的默认 exporter 是 gRPC（无鉴权）——这是 `OTEL_SDK_DISABLED=false` 且没有设置
其他变量时 FastAPI lifespan 装的。传输方式、endpoint 和鉴权设置都只通过环境变量来改；
不需要改代码。

`OTEL_EXPORTER_OTLP_PROTOCOL` 为 span 和指标设定传输方式。要单独设置某一种信号，用
`OTEL_EXPORTER_OTLP_TRACES_PROTOCOL` 或 `OTEL_EXPORTER_OTLP_METRICS_PROTOCOL`；它
优先于通用变量。两种信号用不同协议时，还要设置
`OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` 和 `OTEL_EXPORTER_OTLP_METRICS_ENDPOINT`，因为
gRPC 和 HTTP 监听不同端口。HTTP 的按信号 endpoint 会按原样使用，所以要带上
`/v1/traces` 或 `/v1/metrics`。museloop 接受 `grpc` 和 `http/protobuf`。OTel Python SDK
没有 HTTP/JSON exporter，所以 museloop 会拒绝 `http/json` 以及其他任何取值：
`museloop-server` 会记录 `OTel telemetry init failed; continuing`，并附上指明变量名
和取值的错误，然后在无遥测的情况下运行。

---

## 后端配方

### Datadog

```bash
export OTEL_SDK_DISABLED=false
export OTEL_EXPORTER_OTLP_PROTOCOL=grpc
export OTEL_EXPORTER_OTLP_ENDPOINT=https://otlp.us5.datadoghq.com:4317
export OTEL_EXPORTER_OTLP_HEADERS="dd-api-key=$DD_API_KEY"
```

Datadog 接受 OTLP/gRPC，用 `dd-api-key` 作鉴权头。服务名来自 museloop 的资源属性
（`service.name=museloop`），SDK 会自动设置。

### Honeycomb

```bash
export OTEL_SDK_DISABLED=false
export OTEL_EXPORTER_OTLP_PROTOCOL=grpc
export OTEL_EXPORTER_OTLP_ENDPOINT=https://api.honeycomb.io
export OTEL_EXPORTER_OTLP_HEADERS="x-honeycomb-team=$HONEYCOMB_API_KEY"
```

Honeycomb 同时接受 gRPC 和 HTTP/protobuf。API key 用 `x-honeycomb-team`。多环境部署时，
把 `x-honeycomb-dataset` 设成一个非默认数据集。

### Grafana Cloud（Tempo / Mimir）

```bash
export OTEL_SDK_DISABLED=false
export OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
export OTEL_EXPORTER_OTLP_ENDPOINT=https://otlp-gateway-prod-us-central-0.grafana.net/otlp
export OTEL_EXPORTER_OTLP_HEADERS="authorization=Basic $(printf '%s' "$GRAFANA_INSTANCE_ID:$GRAFANA_API_KEY" | base64 | tr -d '\n')"
```

Grafana Cloud 在标准信号管道里要求 HTTP/protobuf。鉴权是 HTTP Basic，用户名是实例
ID，密码是 API key。`tr -d '\n'` 在 Linux 上很关键：GNU `base64` 每 76 个字符就断开
输出，而 SDK 会丢弃值里含换行的头，并记录一条把该头（连同凭据）原文引用的警告。

### 本地 OpenTelemetry Collector（sidecar）

用于本地开发或由运维自管的采集器：

```bash
# Run the collector locally (e.g. via docker):
docker run --rm -p 4317:4317 -p 4318:4318 \
  -v $(pwd)/otel-config.yaml:/etc/otel-config.yaml \
  otel/opentelemetry-collector-contrib --config /etc/otel-config.yaml

# museloop points at the local collector:
export OTEL_SDK_DISABLED=false
export OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4317
```

一份把 museloop 的 span 和指标转到 stdout 的最小 `otel-config.yaml`：

```yaml
receivers:
  otlp:
    protocols:
      grpc:
      http:
exporters:
  debug:
    verbosity: detailed
service:
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [debug]
    metrics:
      receivers: [otlp]
      exporters: [debug]
```

### 自建 Jaeger（仅链路追踪）

```bash
export OTEL_SDK_DISABLED=false
export OTEL_EXPORTER_OTLP_ENDPOINT=http://jaeger-collector:4317
```

Jaeger 从 v1.35 起原生接受 OTLP；不需要转换层。指标需要单独的 Prometheus /
OpenTelemetry Collector 管道，因为 Jaeger 只接收链路追踪。

---

## 验证连接

设好环境变量之后，重启 museloop 并触发一次智能体之间的派发。发消息这一处
（`terminal_service.send_input`，`handoff` / `assign` / `send_message` 都走它）已被
埋点。在正在运行的会话之外，可以用 `museloop session send` 驱动一次派发：

```bash
# Send a task to a running supervisor session that performs a handoff:
museloop session send museloop-my-session "hand off to the reviewer agent: verify"
```

然后到后端检查：

- 一个名为 `send_message:<orchestration_type>` 的 `execute_tool` span，携带
  `gen_ai.operation.name` 和 `gen_ai.conversation.id`；以及
- `museloop.orchestration.dispatches` 计数器（按 `museloop.orchestration.type` 打标签）
  随每次派发递增。

当前 trace 上下文也会以 W3C `traceparent` 的形式注入到派发给事件插件的事件里，
所以下游消费者可以延续同一条 trace。

`invoke_agent` 和 `chat` 这两个 span 辅助函数（带 `museloop.tier` /
`gen_ai.request.model` 属性）作为库发布，用于给智能体级和模型级调用做埋点；上面那处
派发埋点是这次改动里自带的接线。

如果什么都没到，检查 `museloop-server` 的 stderr——OTel SDK 会就地记录 exporter 的
重试尝试。最常见的失败是：

- **endpoint 协议用错**——`localhost:4317` 是 gRPC，`localhost:4318` 是 HTTP。gRPC
  exporter 指向 HTTP 端口会记录 `StatusCode.UNAVAILABLE` 错误。`http/protobuf`
  exporter 指向 gRPC 端口会记录 `Connection aborted.` 和 `BadStatusLine`，接着是
  `Failed to export spans batch due to timeout, max retries or shutdown`。
- **缺少鉴权头**——Datadog / Honeycomb / Grafana 在 key 不对时会静默拒绝；到后端的
  ingest 日志里找 401/403。
- **TLS 证书校验**——对接带自签证书的内部采集器时，把 `OTEL_EXPORTER_OTLP_CERTIFICATE`
  设成 CA bundle。

---

## 相关链接

- [OTel SDK 环境变量](https://opentelemetry.io/docs/specs/otel/configuration/sdk-environment-variables/)——上游规范。
