# 在 GitHub Codespaces 中工作

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

本项目整体跑在 GitHub Codespace 里。服务器、Web 界面与开发流程都已预先接好——你只
需要启动服务器并转发端口。

## 前置条件

一个启用了 Codespaces 的 GitHub 账号。默认的 Codespace 机器类型（2 vCPU / 8 GB 内存）
对开发和测试来说足够了。

本仓库还没有自带定制的 `.devcontainer/devcontainer.json`，所以 Codespaces 使用默认的
`universal` 镜像。首次构建会安装：

- Python 3.x 与 `uv`（通过默认镜像）
- tmux 与若干 CLI 工具

不需要额外的设置步骤。

## 启动服务器

在 codespace 终端里，位于仓库根目录：

```bash
pkill -9 -f "museloop-server" || true

cd /workspaces/museloop
MUSELOOP_API_HOST=0.0.0.0 \
MUSELOOP_API_PORT=9889 \
MUSELOOP_ALLOWED_HOSTS="*" \
MUSELOOP_WS_ALLOWED_CLIENTS="*" \
  uv run museloop-server --host 0.0.0.0 --port 9889
```

各个变量分别做什么：

| 变量                  | 为什么这样设                                                                                                          |
| ------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| `MUSELOOP_API_HOST=0.0.0.0`    | 绑定所有接口，好让 GitHub 的端口转发代理能访问到服务器。通过转发后的 URL 访问时 `127.0.0.1` 不管用。 |
| `MUSELOOP_API_PORT=9889`       | 转发后的 URL 映射到的端口。                                                                                    |
| `MUSELOOP_ALLOWED_HOSTS="*"`   | FastAPI 的 `TrustedHostMiddleware` 接受转发后的 `*.app.github.dev` 主机名。                                   |
| `MUSELOOP_WS_ALLOWED_CLIENTS="*"` | 对端 IP 为转发代理（而非回环地址）的 WebSocket 连接会被接受。                            |

终端 WebSocket 还会强制检查 `Origin`，以阻止跨站 WebSocket 劫持（CWE-1385）。这里不需要
额外变量：查看器是由 museloop-server 通过同一个转发后的主机名提供的，所以握手中的
`Origin` 主机与其 `Host` 一致，会被当作同源接受。如果你以后要从不属于
museloop-server 主机名的*另一个*源提供查看器，就用
`MUSELOOP_WS_ALLOWED_ORIGINS="https://<that-origin>"` 显式允许那个源。

> **优先用有范围的 host，而不是 `"*"`。** `MUSELOOP_ALLOWED_HOSTS="*"` 会关闭
> `TrustedHostMiddleware` 的 Host 校验，而正是这项校验让 WebSocket 的同源检查能防住
> DNS rebinding。如果你知道自己的 Codespace 主机名，就把
> `MUSELOOP_ALLOWED_HOSTS="<name>-9889.app.github.dev"` 设成它而不是 `"*"`，以保留这层
> 保护。只有在事先无法确定确切主机名时才用 `"*"`。

你应当看到：

```
INFO:     Uvicorn running on http://0.0.0.0:9889 (Press CTRL+C to quit)
```

## 转发端口

1. 打开 codespace 里的 **Ports** 标签页。
2. 如果端口 `9889` 没被列出，就添加它（本地端口 `9889`）。
3. 右键点击那一行，把可见性设为 **Public**，如果你想从没有登录 GitHub 的浏览器里打开
   UI。**Private** 只在已对该 codespace 完成认证的 GitHub.com 标签页里有效。
4. 点击转发后的地址——URL 形如
   `https://<codespace-name>-9889.app.github.dev/`。

打开不带任何路径的裸 URL。`museloop-server` 在 `/` 上提供 Web 界面，而访问任何未知
路径（包括 codespace 外壳那个结尾的 `<environment_details>`）都会返回 **HTTP 404**，
因为这个 SPA 只有一个用于客户端导航的 catch-all 路由。

## 验证

在 codespace 终端内部：

```bash
curl -sS -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9889/health   # 200
curl -sS -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9889/         # 200
```

如果 `/health` 在 codespace 内部返回 200，而转发后的 URL 返回 404，那问题出在端口转发
而不是服务器。重新检查 **Ports** 标签页。

## 排障

| 症状                                                                                  | 原因 / 修复                                                                                                                                |
| ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| 转发后的 URL 立刻返回 404                                                    | 端口 `9889` 没有被转发、codespace 处于挂起状态，或者在无痕标签页里可见性是 **Private**。打开 **Ports** 标签页并唤醒 / 重新添加该端口。 |
| `curl http://127.0.0.1:9889/` 能通，但转发后的 URL 404s                            | codespace 自动挂起了。在 GitHub.com 标签页里打开该 codespace 唤醒它，然后重试。                                               |
| `curl http://127.0.0.1:9889/health` 报连接被拒绝                         | `museloop-server` 进程没在运行。用[启动服务器](#启动服务器)里的命令重启它。                            |
| `curl http://127.0.0.1:9889/some/path` 404 而 `/` 正常                              | 预期之内——只注册了 `/`、`/health`、`/docs` 以及 OpenAPI 路由。其他路径由 Web 界面在客户端处理。               |
| WebSocket 连接失败并报 400/403                                                  | `MUSELOOP_WS_ALLOWED_CLIENTS` 限制得太严。本地开发时把它设成 `"*"`。                                                                |
| 浏览器在转发后的 URL 上显示 "No webpage was found"                                | 要么 codespace 已停止，要么端口没有被转发。见上文。                                                                   |

## 停止服务器

在运行 `museloop-server` 的终端里按 `Ctrl+C`。codespace 会在默认的空闲超时（30 分钟）
后自动挂起；一旦 codespace 挂起，转发后的 URL 就会开始返回 404。
