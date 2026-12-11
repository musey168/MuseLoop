# 远程 CLI 参考

> 本文为上游归档快照，介绍实验性的 `museloop remote` 命令及其检查项，仅供追溯参考。

`museloop remote` 为实验性的 Remote museloop 机器保存本地注册信息，并检查笔记本与远程端的前置条件。它在检查过程中从不创建云资源，也不改动已注册的机器。SSH 阶段使用用户的 SSH 配置，可打开 SSM 会话（完整检查期间最多三个）。`check` 始终使用 SSH 主机 `museloop-<box>`；若按指南配置为 `Host museloop-box`，则把机器注册为 `box`。

```bash
museloop remote add box \
  --instance-id i-0123456789abcdef \
  --region us-east-1 \
  --profile work
museloop remote list
museloop remote check box
museloop remote check box --json
museloop remote remove box
```

`add` 以仅所有者可访问的权限，把实例、AWS region 和 profile 记入 museloop 的配置目录。`--mode herdr` 是默认值；用 `--mode tmux` 支持基于 tmux 的机器。`--user` 可选地把机器的 Linux 用户记入注册信息并显示在 `list` 中；当前检查并不使用它。

`check` 在全部适用的检查都通过时返回零，有需要修复的项时返回一，输入非法或注册信息不可用/损坏时返回二。它只检查：已安装命令的版本；选定的 AWS profile 与身份；EC2 与 SSM 状态；本地 SSH 密钥/配置是否存在；以及在这些前置条件通过后的 SSH 连通性与机器的版本/健康端点。它的 AWS 与 SSH 调用都是只读的。它不会直接执行 `aws sso login`、`ssh-keygen` 或任何远程设置命令。
