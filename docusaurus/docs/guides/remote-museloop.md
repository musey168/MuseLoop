---
sidebar_position: 3
---

# 远程 museloop：在常开机器上运行 museloop

在笔记本上跑 museloop，等于把智能体绑在它的电量、睡眠周期和可用内存上。一台常开的 Linux 机器能让长时间运行的智能体在你合上笔记本时继续干活。你从笔记本连上去看它们或跟它们一起工作；机器那边运行智能体、终端服务和 museloop 服务。

本页是一张地图。真正创建资源的命令和搭建流程，请按[完整的远程 museloop 指南](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md)操作。

:::tip[先读完整指南]
在 AWS 里创建任何东西之前，先读[分步说明](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#分步说明)。它讲的是 IAM、网络、实例、SSH 主机密钥、备份和销毁。本页是一张地图，替代不了那些步骤。
:::

## 各部分怎么拼在一起

```text
laptop                                   always-on EC2 box
------                                   -----------------
herdr window -- SSH over SSM ---------> herdr-museloop.service -> agent panes
browser      -- SSH tunnel -----------> museloop-server.service (loopback only)
                                         museloop-backup.timer -> optional S3 backup
```

指南用 arm64 上的 Ubuntu 24.04。SSH 走 AWS Systems Manager Session Manager（SSM），所以安全组不需要任何入站端口。`museloop-server` 监听机器的回环地址，而不是公网。实例的 systemd 服务让远程终端服务和 museloop 独立于你的笔记本持续运行。

终端服务是 **herdr**，它提供可保存的机器和可重连的终端 UI。

## 快速开始

1. **准备笔记本。** 安装 AWS CLI v2、Session Manager 插件、OpenSSH 和 herdr。使用具备[指南](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#1-准备笔记本)所述权限的短期 AWS 登录。笔记本和机器上的 herdr 版本要一致。
2. **创建 AWS 资源。** 按[创建 AWS 资源](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#2-创建-aws-资源)创建限定范围的实例角色、无入站规则的安全组和一台 EC2 实例。备份还需要额外的 bucket 与 key 配置。
3. **搭好机器。** 数据卷、配置和服务检查按[搭好机器](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#3-搭好机器)操作。
4. **配置基于 SSM 的 SSH。** 把你的公钥装到机器上，配置 SSH 时使用 SSM 代理、固定的主机密钥，并禁用 agent 转发。参见[连接：在 SSM 里跑 SSH](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#4-连接在-ssm-里跑-ssh)。不要把你笔记本的 AWS 凭证复制到机器上。
5. **检查服务并接入。** 按[检查服务并登录](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#5-检查服务并登录)所述验证服务并在机器上登录各智能体 CLI。然后按下文用 herdr 接入。

机器运行期间会产生云费用。动手之前先读指南里的[安全要点速览](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#安全要点速览)。

## 实验性的 `museloop remote` 命令

`museloop remote` 在**你的笔记本上**注册机器并检查前置条件。这些命令是实验性的：它们不创建云资源、不在机器上安装 museloop，也不替你配 SSH。选项、退出码和检查范围见 [Remote CLI 参考](https://github.com/musey168/museloop/blob/main/docs/upstream/remote-cli.md)。

用指南里的 SSH 别名 `museloop-box`，注册名为 `box` 的机器：`check` 会连接 SSH 主机 `museloop-<box>`。替换成你的实例 ID（`i-` 后面 8 或 17 位十六进制数字）、AWS region 和 profile。命令里的 region 只是示意；请用你的机器实际所在的 region。

检查机器之前先把 SSH 别名配好；光有注册并不等于 SSH 配置。

```bash
museloop remote add box \
  --instance-id i-<hex-digits> \
  --region us-east-1 \
  --profile work
museloop remote list
museloop remote check box
museloop remote check box --json
museloop remote remove box
```

`add` 保存一条本地注册；默认是 herdr 模式。`--user` 只记录一个用于显示的 Linux 用户，不改变检查内容。`list` 显示已注册的机器，`remove` 只删除本地注册。`check` 报告笔记本、AWS、SSH 和机器健康状况等前置条件；它不执行搭建。它可能通过你的 SSM 配置发起 SSH 连接，但不会改动机器。

:::note[连接仍需手动]
`museloop remote` 只有 `add`、`check`、`list`、`remove` 四个子命令，不负责建立连接。
接入按完整指南里的 SSH 与接入步骤手工做。
:::

## 接入你的智能体

### Herdr 模式

完成指南的 SSH 配置后，在笔记本上用 herdr 注册远程会话。把实例 ID 换成你自己的：

```bash
herdr machine add museloop-box --remote-session museloop-<instance-id> --label museloop-box
herdr
```

指南把会话命名为 `museloop-<instance-id>`。如果 herdr 在保存机器时提议停掉远程服务，回答 **No**。你也可以[直接接入或检查状态](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#6-从笔记本接入)。笔记本上的 herdr 窗口只是看留在机器上的服务和智能体的一个视图。

### 仪表盘

指南里可选的 `museloop-box-dash` SSH 别名把笔记本的 19889 端口转发到机器的回环端口 9889。配好该别名后，打开隧道并访问 `http://127.0.0.1:19889`：

```bash
ssh -N museloop-box-dash
```

不要把仪表盘暴露在公网接口上。[完整接入说明](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#6-从笔记本接入)给出了 SSH 配置。

## 如果接不上

先从[指南的服务检查](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#5-检查服务并登录)入手，而不是盲目改动实例或重启智能体。

1. 检查笔记本的 AWS 登录和实例所在的 region。SSO 会话过期时，即使实例健康也连不上 SSH-over-SSM。
2. 确认机器在运行且已注册到 SSM。SSH-over-SSM 依赖 Session Manager 插件和机器上的 SSM agent。
3. 检查 SSH 别名解析到预期的实例，并且用的是固定主机密钥。Remote CLI 参考说明了为什么本地注册名和 SSH 别名不同。
4. 在机器上确认终端服务和 `museloop-server` 服务处于活动状态。
5. 如果只有仪表盘不可达，验证可选的隧道别名和它转发的端口。herdr 会话能正常用，并不代表另开了一条 SSH 隧道。

[完整指南的常见问题](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#常见问题) 涵盖重连、服务重启和 Session Manager 的 Run As 设置。

:::note[检查修不好机器]
`museloop remote check box` 只报告它能观察到的内容，不会碰配置。检查失败并不授权它去登录、装工具、改实例角色或改服务。按完整指南把报告的前置条件修好，再检查一次。
:::

## 安全与限制

- **保持网络封闭。** SSH 走 SSM，安全组无入站规则，固定 SSH 主机密钥，`ForwardAgent no`。Session Manager 不记录在 SSH 会话里敲的命令。
- **限制云权限。** 机器上的每个智能体都能用实例角色，所以要把它限定到所需的资源。限制 `ssm:SendCommand`：它以 root 身份在实例上执行。
- **把智能体用户当成不可信。** 智能体可以读该用户的文件和已保存的 CLI 登录信息。智能体用户不该属于 `sudo` 或 Docker 组。笔记本的凭证留在笔记本上。
- **为运维留预算。** AWS 资源由你自己创建、付费、更新，并最终销毁。备份和恢复需要刻意配置；停掉的实例跑不了智能体。
- **弄清检查意味着什么。** `museloop remote check` 是前置条件检查，不是开通、安全审计或修复工具。检查通过不代表授权更宽的云访问，也不验证你的备份。

详细的威胁模型与运维流程，请读[安全要点速览](https://github.com/musey168/museloop/blob/main/docs/upstream/remote.md#安全要点速览)和 [CLI 参考](https://github.com/musey168/museloop/blob/main/docs/upstream/remote-cli.md)。
