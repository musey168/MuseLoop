# Devcontainer Feature（museloop）

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

本文描述如何使用官方的 museloop devcontainer feature、如何在本地验证它，以及它应如何发布。

## 目标

用一个 feature 块在 devcontainer 内安装 museloop，可选构建 Web UI 资源，并可选自动启动 `museloop-server`。

## 选项

该 feature 支持以下选项：

- `version`（字符串，默认：`latest`）——要检出的 git ref（`latest`、tag 或 commit SHA）
- `webui`（布尔，默认：`false`）——在安装期间构建 web 资源
- `port`（字符串，默认：`9889`）——entrypoint 自动启动所用的服务器端口
- `autostart`（布尔，默认：`false`）——容器启动时运行 `museloop-server`

## 用法

### 1) 使用已发布的 feature（推荐）

发布到 GHCR 后使用：

```json
{
  "features": {
    "ghcr.io/musey168/museloop/museloop:2": {
      "version": "latest",
      "webui": false,
      "port": "9889",
      "autostart": false
    }
  }
}
```

### 2) 使用本地 feature（用于开发与测试）

直接从仓库检出中使用：

```json
{
  "features": {
    "./.devcontainer/features/museloop": {
      "version": "latest",
      "webui": false,
      "port": "9889",
      "autostart": false
    }
  }
}
```

如果启用 `webui: true`，确保容器中可用 `npm`（例如通过添加 `ghcr.io/devcontainers/features/node:1`）。

## 验证

### 强制冒烟检查

在目标容器环境中运行：

```bash
sudo VERSION=latest WEBUI=false AUTOSTART=false bash .devcontainer/features/museloop/install.sh
museloop --help
museloop-server --help
```

### 可选完整检查

```bash
sudo VERSION=latest WEBUI=true AUTOSTART=false bash .devcontainer/features/museloop/install.sh
```

然后针对所选版本验证以下 web 产物布局之一存在：

- `/usr/local/share/museloop/repo/web/dist/index.html`（较旧的布局）
- `/usr/local/share/museloop/repo/src/museloop/web_ui/index.html`（当前布局）

## 备注

- 默认仓库来源为官方上游：`https://github.com/musey168/museloop.git`
- `REPO_URL` 仅在测试/自定义分叉时可覆盖
- feature 清单依赖 `ghcr.io/devcontainers/features/python:1` 以保证 `pip` 可用

## 发布计划

1. 让 feature 留在草稿 PR 中，直到冒烟检查通过。
2. 审查通过后合并到 `main`。
3. 构建并发布 feature 产物到 `ghcr.io/musey168/museloop/museloop`，使用主标签 `:2` 和不可变的版本标签。
4. 更新仓库的文档/示例，改用已发布的 registry 引用。
5. 通过从已发布的 feature 块创建一个全新的 devcontainer 来运行发布后验证。
6. 在发布说明中宣布可用性，并包含回滚说明（固定到之前已知良好的 feature 标签）。
