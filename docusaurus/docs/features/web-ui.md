---
sidebar_position: 5
---

# Web 界面

museloop 自带一套浏览器端仪表盘，用来管理智能体、终端和流程。预构建的界面打包在 Python wheel 里，所以使用它**不需要 Node.js，也不用 `npm install`**。

## 启动 Web 界面

### 生产模式（推荐）

```bash
museloop-server
```

在浏览器里打开 `http://localhost:9889`。服务器在同一个进程里既提供 API，也提供预构建的前端。

仓库里的 `scripts/serve-local.sh` 跑的是同一套服务，默认端口是 8000 而不是 9889：

```bash
scripts/serve-local.sh    # 监听 127.0.0.1:8000，后台运行
```

### 开发模式（热重载）

给做前端开发的贡献者：

```bash
# 终端 1 -- 后端
museloop-server

# 终端 2 -- 前端开发服务器（需要 Node.js 22.22.2 或更高版本）
cd web/
npm install        # 只在首次
npm run dev        # 启动在 http://localhost:5173
```

打开 `http://localhost:5173`。Vite 开发服务器把 API 请求代理到 9889 端口上的后端。

## 页面

界面用 hash 路由，当前标签页记在 URL 里（`#/flows`、`#/agent/<id>`），刷新、后退和
手机切后台都不会丢位置。标签页的定义在 `web/src/router.ts` 的 `TAB_KEYS` 里：

| 路由 | 标签页 | 内容 |
|------|--------|------|
| `#/home` | 首页 | 概览 |
| `#/profiles` | 配置档案 | 浏览、安装和编写智能体配置档案 |
| `#/agents` | 智能体 | 创建智能体并管理会话 |
| `#/flows` | 定时任务 | 定时流程、下次运行时间、启用与停用 |
| `#/settings` | 设置 | 智能体目录与服务访问 |
| `#/memory` | 记忆 | 已存储的记忆 |
| `#/workflows` | 工作流 | 工作流及其运行记录 |
| `#/plugins` | 插件 | 智能体插件 |
| `#/workspace` | 工作区 | 并排显示终端 |

窄屏上多出 `收件箱`、`新建智能体`、`更多` 三个入口。

## 功能

- **会话仪表盘** -- 一眼看到所有活动会话及其终端
- **终端状态** -- 实时的 IDLE / PROCESSING / COMPLETED / ERROR 指示
- **终端输出** -- 每个智能体的实时流式滚动输出
- **WebSocket PTY** -- 从浏览器获得完整的交互式终端（`/terminals/{id}/ws`）
- **inbox 监控** -- 查看每个终端待投递和已投递的消息
- **Profile 管理** -- 浏览、搜索、创建（从模板或从零开始）、编辑、克隆、删除智能体 profile，每次写入前都做校验
- **流程管理** -- 查看定时流程、下次运行时间、启用/停用
- **设置** -- 在界面里配置智能体目录、skill 目录、记忆和后端
- **会话控制** -- 从浏览器启动会话、发送消息、关闭会话

## 通过 SSH 远程访问

如果 museloop 跑在远程主机上（云开发桌面、EC2 等），用 SSH 转发端口：

```bash
# 生产模式 -- 单个端口
ssh -L 9889:localhost:9889 your-remote-host

# 开发模式 -- 同时转发前端和后端
ssh -L 5173:localhost:5173 -L 9889:localhost:9889 your-remote-host
```

然后在本机打开 `http://localhost:9889`（开发模式用 `:5173`）。

用 `scripts/serve-local.sh` 起在本机 8000 端口上时，转发 8000 即可：

```bash
ssh -L 8000:localhost:8000 your-remote-host
```

## 自定义主机与端口

```bash
museloop-server --host 0.0.0.0 --port 9889
```

:::caution
绑定到 `0.0.0.0` 会把服务器暴露到网络上。WebSocket PTY 端点提供完整的终端访问，且默认不认证。只在可信网络里这样做，或者放在带认证的反向代理后面。
:::

## 重新构建前端

只有改动 `web/` 下的文件时才需要：

```bash
cd web/
npm install && npm run build   # 输出到 src/museloop/web_ui/
uv tool install . --reinstall  # 用新构建重新打包 wheel
```

## 架构

Web 界面是一个用 Vite 构建的 React/TypeScript 应用。生产环境下，编译后的静态资源被打进 `src/museloop/web_ui/` 处的 museloop Python 包里，由 FastAPI 后端直接提供。不需要单独的前端进程。
