# 远程 museloop：在常开的 EC2 机器上运行 museloop

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

笔记本上的 museloop 一旦笔记本休眠或重启就停了。长任务没法跑过夜，而且智能体一多
就可能占满磁盘或内存。

远程 museloop 把 museloop 搬到 AWS 上一台常开的 Linux 机器上。智能体在那边以 systemd
运行。你的笔记本上只保留一扇望向它们的窗。

本页是用户指南。参考搭建就是 [`examples/remote/ec2/`](../examples/remote/ec2/README.md)
里的示例（PR #1316）。指南里会链接到那些文件去看细节。

> **今天有什么。** 本指南用的是 **herdr 模式**。示例里也有 tmux 模式。实验性的
> [`museloop remote add/list/remove/check` 命令](remote-cli.md)用来登记机器并检查
> 前置条件；`museloop remote connect` **还不存在**。见[接下来](#接下来)。

## 为什么要在机器上跑 museloop

- 笔记本睡着、合盖或重启时，你的智能体照常工作。
- 机器空间充足：默认 16 vCPU、64 GiB。
- 不对互联网开放。没有入站端口，museloop-server 只监听 `127.0.0.1`。
- 你笔记本上的云凭据永远不上机器。机器用它自己那个权限很窄的实例角色。

它运行期间要花钱，而且 AWS 资源要你手工搭。如果你只是偶尔需要 museloop，笔记本更简单。

## 整体是怎么拼起来的

```text
laptop                                  EC2 box (Ubuntu 24.04 arm64)
------                                  ----------------------------
herdr window  --ssh inside SSM------->  herdr-museloop.service   the agents' panes
browser       --ssh -L 19889:9889---->  museloop-server.service  127.0.0.1:9889 only
                                        museloop-backup.timer    nightly backup
```

- SSH 跑在 AWS Session Manager（SSM）会话里面。所以不用开任何端口。
- 智能体以一个没有 `sudo` 的 Linux 用户身份运行。我们建议用 `museloop-herdr` 这个名字。
  示例接受任意名字（`BOX_USER`），本指南所有示例里都用 `museloop-herdr`。

## 快速开始

简版。每一行都在[分步说明](#分步说明)里有解释。

1. 在笔记本上装 AWS CLI v2、`session-manager-plugin` 程序和 herdr。登录 AWS。
2. 创建实例角色、安全组（无入站规则）和实例。可选地创建备份密钥与备份桶。
3. 在机器上以 root 运行示例的 `bootstrap.sh`。它会装好一切并建立 `museloop-herdr` 用户。
4. 为 `museloop-herdr` 添加你的公钥，并把 SSH 配置块加到 `~/.ssh/config`。
5. 检查服务，然后在机器上登录你的各个智能体 CLI。
6. 在笔记本上运行 `herdr machine add museloop-box --remote-session museloop-<instance-id> --label museloop-box`，然后运行 `herdr`。

把每个 `<...>` 占位符换成你自己的值：

| 占位符 | 含义 |
|---|---|
| `<profile>`、`<region>` | 你的 AWS CLI profile 与区域 |
| `<instance-id>`、`<sg-id>`、`<vpc-id>`、`<subnet-id>`、`<data-volume-id>` | 你创建或挑选的 id |
| `<role>`、`<instance-profile>`、`<sg-name>` | 你起的名字 |
| `<backup-bucket>`、`<backup-key-arn>` | 备份桶及其 KMS key（可选） |
| `<command-id>`、`<ami-id>` | AWS 打印出来的 id |

## 分步说明

### 1. 准备笔记本

你需要：
- AWS CLI v2，以及 `session-manager-plugin` 程序；
- `ssh`；
- `jq`；
- herdr。它的版本必须与机器上的相同。
- 一个能创建第 2 步资源、并能对实例调用 `ssm:StartSession` 的 AWS 登录。

```bash
aws --version                      # aws-cli/2.x
session-manager-plugin --version
herdr --version                    # the same version as on the box
aws sso login --profile <profile>
ssh-keygen -t ed25519 -f ~/.ssh/museloop-box_ed25519 -C museloop-box   # if you have no key; only the .pub half goes to the box
```

用 AWS SSO 或其他短期登录方式。不要把长期访问密钥放到机器上。你笔记本的凭据留在笔记本。

### 2. 创建 AWS 资源

示例里没有任何东西会替你创建 AWS 资源。每条命令都要你自己跑。示例的
[README](../examples/remote/ec2/README.md#quick-start) 里全都有；这里是简版。

**机器类型与镜像**（Ubuntu 24.04 arm64）：

```bash
aws ec2 describe-instance-type-offerings --profile <profile> --region <region> \
  --location-type availability-zone --filters Name=instance-type,Values=m8g.4xlarge,m7g.4xlarge \
  --query 'InstanceTypeOfferings[].[InstanceType,Location]' --output table
aws ssm get-parameter --profile <profile> --region <region> \
  --name /aws/service/canonical/ubuntu/server/24.04/stable/current/arm64/hvm/ebs-gp3/ami-id \
  --query Parameter.Value --output text
```

**实例角色。** 先填好
[`iam/instance-role-policy.json.example`](../examples/remote/ec2/iam/instance-role-policy.json.example)，
再读一下 [IAM 说明](../examples/remote/ec2/iam/README.md)。那里的 ARN 形式都标着
「使用前请确认」。

```bash
aws iam create-role --profile <profile> --role-name <role> \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
aws iam put-role-policy --profile <profile> --role-name <role> --policy-name museloop-box \
  --policy-document file://instance-role-policy.json
aws iam create-instance-profile --profile <profile> --instance-profile-name <instance-profile>
aws iam add-role-to-instance-profile --profile <profile> --instance-profile-name <instance-profile> --role-name <role>
```

**一个没有入站规则的安全组，以及实例。** 要求 IMDSv2。数据卷加密，且在实例终止后仍保留。

```bash
aws ec2 create-security-group --profile <profile> --region <region> --vpc-id <vpc-id> \
  --group-name <sg-name> --description "museloop box: no inbound"
aws ec2 run-instances --profile <profile> --region <region> \
  --image-id <ami-id> --instance-type m8g.4xlarge \
  --subnet-id <subnet-id> --security-group-ids <sg-id> \
  --iam-instance-profile Name=<instance-profile> \
  --metadata-options HttpTokens=required,HttpPutResponseHopLimit=1,HttpEndpoint=enabled \
  --block-device-mappings '[
    {"DeviceName":"/dev/sda1","Ebs":{"VolumeSize":50,"VolumeType":"gp3","Encrypted":true}},
    {"DeviceName":"/dev/sdf","Ebs":{"VolumeSize":200,"VolumeType":"gp3","Encrypted":true,"DeleteOnTermination":false}}]' \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=museloop-box}]'
```

子网需要出站互联网（NAT 网关，或者配了无入站规则的公网 IP），或者为 SSM、Bedrock
和 S3 配 VPC 端点。

记下数据卷的 id。`bootstrap.sh` 按这个 id 找磁盘：

```bash
aws ec2 describe-instances --profile <profile> --region <region> --instance-ids <instance-id> \
  --query 'Reservations[].Instances[].BlockDeviceMappings[?DeviceName==`/dev/sdf`].Ebs.VolumeId' --output text
```

**等 SSM 就绪。** 它应该打印 `Online`：

```bash
aws ssm describe-instance-information --profile <profile> --region <region> \
  --filters Key=InstanceIds,Values=<instance-id> \
  --query 'InstanceInformationList[].PingStatus' --output text
```

**检查安全组。** 它应该打印 `[[]]`：

```bash
aws ec2 describe-security-groups --profile <profile> --region <region> --group-ids <sg-id> \
  --query 'SecurityGroups[].IpPermissions'
```

#### 可选：备份密钥与备份桶

不想做 S3 备份就跳过这一步。机器本地仍然保留 14 份副本。

备份里含消息文本，所以要像对待机器本身那样对待那个桶。按顺序做：

1. **创建 KMS key。** 用默认密钥策略时，角色的 `BackupKey` 语句（见
   [IAM 说明](../examples/remote/ec2/iam/README.md)）就够用。如果你自己写密钥策略，
   要保留那条启用 IAM 策略的语句。

   ```bash
   aws kms create-key --profile <profile> --region <region> --description "museloop box backups" \
     --query KeyMetadata.Arn --output text
   ```

2. **创建桶。** 它是私有的、带版本控制的、用那个 key 加密。先填好
   [`iam/backup-bucket-policy.json.example`](../examples/remote/ec2/iam/backup-bucket-policy.json.example)。
   该策略只允许 TLS，且只允许使用这个 key 的上传。

   ```bash
   aws s3api create-bucket --profile <profile> --bucket <backup-bucket> --region <region> \
     --create-bucket-configuration LocationConstraint=<region>
   aws s3api put-public-access-block --profile <profile> --bucket <backup-bucket> \
     --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
   aws s3api put-bucket-versioning --profile <profile> --bucket <backup-bucket> --versioning-configuration Status=Enabled
   aws s3api put-bucket-encryption --profile <profile> --bucket <backup-bucket> --server-side-encryption-configuration \
     '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms","KMSMasterKeyID":"<backup-key-arn>"}}]}'
   aws s3api put-bucket-policy --profile <profile> --bucket <backup-bucket> --policy file://backup-bucket-policy.json
   ```

   在 `us-east-1`，省掉 `--create-bucket-configuration LocationConstraint=<region>`。

3. **检查。** 它应该打印 `Enabled`：

   ```bash
   aws s3api get-bucket-versioning --profile <profile> --bucket <backup-bucket>
   ```

4. **授权给角色。** 在实例角色策略里保留角色的备份语句（`WriteAndReadBackupsOnly` 和
   `BackupKey`），填好后用 `aws iam put-role-policy` 再应用一次。

你可以从角色里去掉 `s3:GetObject`。那样智能体就没法从 S3 里读旧备份。代价是恢复要从
笔记本走：下载备份、拷到机器上，再跑 `restore.sh`。无论哪种情况都要保留 `kms:Decrypt`，
因为大文件上传需要它。

### 3. 搭好机器

`bootstrap.sh` 负责搭建，以 root 身份运行，源码检出目录要在机器用户的 home 之外。它会
安装各种工具（每次下载都按 sha256 校验）、建立 `museloop-herdr` 用户和数据卷，并写入
配置文件与 systemd 单元。重复运行是安全的。它会启用并启动这些单元，除非你加了
`--no-start`。

**先搞清楚「Session Manager shell」落在哪里。** 如果你账号里开了 Session Manager 的
"Run As"，`aws ssm start-session` 会以 Run As 用户而不是 `ssm-user` 打开 shell。在真实
机器上那个用户是机器用户，而它没有 `sudo`。所以那个「管理员 shell」并不是管理员 shell。

在笔记本上查一下：

```bash
aws ssm get-document --profile <profile> --region <region> --name SSM-SessionManagerRunShell \
  --query Content --output text | jq '.inputs.runAsEnabled'
```

- `true`：Session Manager shell **不是**管理员 shell。管理员步骤用 Run Command 做。
- `false`，或者该文档不存在：Run As 是关的。你愿意的话可以在 Session Manager shell
  里用 `sudo -i`。

**Run Command 两种情况都能用。** `AWS-RunShellScript` 以 root 运行，不需要 shell。你需要
在实例上有 `ssm:SendCommand` 权限：

```bash
aws ssm send-command --profile <profile> --region <region> --instance-ids <instance-id> \
  --document-name AWS-RunShellScript --comment "remote museloop: show the uid" \
  --parameters 'commands=["id -u"]' --query Command.CommandId --output text
aws ssm get-command-invocation --profile <profile> --region <region> \
  --command-id <command-id> --instance-id <instance-id> --query '[Status,StandardOutputContent]'
```

它应该打印 `Success` 和 `0`。

下面所有内容都以 root 运行。用 `sudo -i`，或者把每一行放进 Run Command 的 `commands`
列表里。

```bash
install -d -m 0755 /opt/museloop-box-src
git clone https://github.com/musey168/museloop.git /opt/museloop-box-src/museloop
```

写出设置文件 `/opt/museloop-box-src/box-settings.env`，每行一个 `KEY=VALUE`。示例 README
列出了每一项设置以及去哪儿找对应的校验和（[第 6 步](../examples/remote/ec2/README.md#6-first-login-and-your-ssh-key)）。
下面这些是这里要紧的行：

```text
BOX_USER=museloop-herdr
BOX_UID=2001
BOX_HOME=/home/museloop-herdr
DATA_MOUNT=/home/museloop-herdr
BOX_SSH_PUBLIC_KEY=<the line from your .pub file>
DATA_VOLUME_ID=<data-volume-id>
HERDR_VERSION=<the laptop's herdr version>
HERDR_SHA256=<sha256 of herdr-linux-aarch64>
MUSELOOP_REF=<the museloop commit or tag to install>
BACKUP_S3_URI=s3://<backup-bucket>/museloop-box/        # optional
BACKUP_KMS_KEY_ARN=<backup-key-arn>                # optional
AWS_CLI_VERSION=<version>
AWS_CLI_SHA256=<sha256>
SAM_VERSION=<version>
SAM_SHA256=<sha256>
YAZI_SHA256=<sha256>
HELIX_SHA256=<sha256>
UV_VERSION=<version>
UV_SHA256=<sha256>
```

- `BOX_UID` 是 1000 到 59999 之间的数字，而且你永远不要改它。挑一个没被占用的较大
  uid，比如 2001。确保 `getent passwd <uid>` 什么都不打印。
- `DATA_MOUNT` 等于 `BOX_HOME` 意味着把数据卷直接挂成 home 本身。
- 该文件必须属于 root，不能组可写或其他用户可写，而且要在 home 之外。`bootstrap.sh`
  会拒绝其他任何情况。

然后运行它。先做 dry run。`--format-new-volume` 只用于第一次运行，而且只会格式化与
`DATA_VOLUME_ID` 匹配的空白磁盘：

```bash
bash /opt/museloop-box-src/museloop/examples/remote/ec2/bootstrap.sh \
  --settings /opt/museloop-box-src/box-settings.env --dry-run --format-new-volume
bash /opt/museloop-box-src/museloop/examples/remote/ec2/bootstrap.sh \
  --settings /opt/museloop-box-src/box-settings.env --format-new-volume
```

**你的 SSH 密钥。** `bootstrap.sh` 会在缺少该行时安装 `BOX_SSH_PUBLIC_KEY`。或者以机器
用户身份手工把那行 `.pub` 加进去，目录权限 0700、文件权限 0600：

```bash
runuser -u museloop-herdr -- env HOME=/home/museloop-herdr sh -c \
  'umask 077; mkdir -p ~/.ssh; printf "%s\n" "<the line from your .pub file>" >> ~/.ssh/authorized_keys'
```

绝不要把私钥拷到机器上。

**检查：** `systemctl is-enabled herdr-museloop.service museloop-server.service museloop-backup.timer` 会打印三次 `enabled`。

### 4. 连接：在 SSM 里跑 SSH

把下面这段放在笔记本 `~/.ssh/config` 里任何 `Host *` 块的上方。它就是
[`ssh/config.snippet`](../examples/remote/ec2/ssh/config.snippet)，把你的 profile、
区域和密钥填进去：

```text
Host museloop-box
  HostName <instance-id>
  User museloop-herdr
  IdentityFile ~/.ssh/museloop-box_ed25519
  ProxyCommand sh -c "aws ssm start-session --profile <profile> --region <region> --target %h --document-name AWS-StartSSHSession --parameters 'portNumber=%p'"
  ForwardAgent no
  ServerAliveInterval 30
  ServerAliveCountMax 4
```

把仪表盘那一条也加上：

```text
Host museloop-box-dash
  HostName <instance-id>
  User museloop-herdr
  IdentityFile ~/.ssh/museloop-box_ed25519
  ProxyCommand sh -c "aws ssm start-session --profile <profile> --region <region> --target %h --document-name AWS-StartSSHSession --parameters 'portNumber=%p'"
  ForwardAgent no
  LocalForward 19889 127.0.0.1:9889
  ExitOnForwardFailure yes
```

**检查：** `ssh museloop-box true` 以 0 退出，且 `ssh -G museloop-box | grep -i '^forwardagent'`
打印 `forwardagent no`。

第一次连接时 ssh 会要你接受主机密钥。与其盲信，不如通过 Run Command 读出机器的密钥
（`cat /etc/ssh/ssh_host_ed25519_key.pub`）来比对。

### 5. 检查服务并登录

`bootstrap.sh` 已经启动了服务。以 root 身份（Run Command，或 `sudo -i`）检查它们：

```bash
systemctl is-active herdr-museloop.service museloop-server.service museloop-backup.timer
```

**检查：** 在笔记本上，等服务器开始监听：

```bash
ssh museloop-box 'for i in $(seq 1 30); do curl -fsS http://127.0.0.1:9889/health && break; sleep 1; done'
```

然后**在机器上**以 `museloop-herdr` 身份登录各个智能体 CLI。不要从笔记本拷贝登录文件：
- Bedrock 上的 Claude Code 使用实例角色。见
  [`config/claude-settings.box.json.example`](../examples/remote/ec2/config/claude-settings.box.json.example)。
- Codex：`codex login --device-auth`。
- GitHub：`gh auth login`，不要额外的 scope。
- linux-arm64 上的 kiro-cli 尚未确认。

Claude Code 第一次在某个目录会问是否信任它，而 museloop 的启动会等着这个问题回答。
在每个你要用的目录里打开一次 `claude`。绝不要信任整个 home。

示例是按悉尼配的：它的 role 与设置里的模型 id 都以 `au.` 开头。在别的区域要改掉。见
[悉尼的 Bedrock](../examples/remote/ec2/README.md#bedrock-in-sydney)。

### 6. 从笔记本接入

把机器登记一次：

```bash
herdr machine add museloop-box --remote-session museloop-<instance-id> --label museloop-box
```

如果它问要不要停掉远程服务器，回答 **否**。之后直接跑 `herdr` 就会在侧栏里看到这台
机器，并自动重连。

你也可以直接进机器的会话：

```bash
herdr --remote museloop-box --session museloop-<instance-id>
herdr machine status museloop-box       # check without attaching
```

会话名在机器上的 `/etc/museloop-box/box.env` 里。

**仪表盘。** 开一个隧道，然后浏览 `http://127.0.0.1:19889`：

```bash
ssh -N museloop-box-dash
```

19889 端口不会和你笔记本上跑在 9889 的 museloop 冲突。

现在在 SSH shell 或 herdr 窗格里用 `museloop launch` 在机器上启动一个智能体。机器有它
自己的 museloop home。不要把笔记本的 museloop 指到机器的文件上。

## 第二天

**重启之后，或者停机再开机之后。** 各个单元会自己回来，会话名保持不变。窗格和智能体
不会回来，所以要重新启动它们。
- 先清掉旧的会话记录：`museloop shutdown --session <name>`。
- 检查机器：`ssh museloop-box 'bash -lc /usr/local/lib/museloop-box/box-resume.sh'`。它打印
  `All up.`

**升级 museloop。** 以 root 身份，用新的 `MUSELOOP_REF` 再跑一次 `bootstrap.sh`，然后
`systemctl restart museloop-server`。

**升级 herdr。** 笔记本和机器必须跑**同一个**版本。不匹配会让 museloop 调用报
`protocol_mismatch` 失败。绝不要只在一侧跑 `herdr update`。先停掉智能体，两边都升级，
重启 `herdr-museloop`，然后重新启动智能体。用 `herdr status` 检查。

**备份。** `museloop-backup.timer` 每晚做一次 SQLite 备份，校验副本，如果你配了桶就
上传。
- 每月试一次恢复。它不会碰任何线上东西：
  `/usr/local/lib/museloop-box/restore.sh --drill <backup>`。
- 给数据卷加上 EBS 快照，用于整机恢复。
- home 本身是数据卷时，`box.env` 只存在于 `/etc/museloop-box/`。整机恢复前要手工
  复制出来。
- 更多内容见示例的[备份与恢复](../examples/remote/ec2/README.md#backups-and-restore)。

**成本。** 账单的大头是实例。空闲时就把它停掉。停掉的机器仍然要为其卷和快照付费，
所以先设一个预算告警。

```bash
aws ec2 stop-instances --profile <profile> --region <region> --instance-ids <instance-id>
aws ec2 start-instances --profile <profile> --region <region> --instance-ids <instance-id>
```

**拆掉它。** 终止实例前先拿到一次 OK，删除任何数据（数据卷、快照、桶、KMS key）前
再单独拿一次 OK。数据卷是刻意在终止后仍保留的。命令见示例的
[拆除章节](../examples/remote/ec2/README.md#teardown-and-cost)。然后把 `museloop-box`
与 `museloop-box-dash` 两个条目从 `~/.ssh/config` 里删掉，跑 `ssh-keygen -R <instance-id>`，
再跑 `herdr machine remove museloop-box`。

## 安全要点速览

- **没有入站端口。** SSH 跑在 SSM 里面。Session Manager 不记录你在 SSH 会话里输入的
  内容，所以它不是审计线索。
- **笔记本的凭据留在笔记本。** SSH 块里有 `ForwardAgent no`（用 `ssh -G` 检查），也
  没有加任何 `SendEnv`。
- **Run Command 就是 root。** 任何在实例上有 `ssm:SendCommand` 的人都能以 root 在上面
  运行任何东西。只把它给管理员 profile，并限定到这台实例。
- **实例角色是智能体在你账号里能做什么的上限。** 机器上每个智能体都能用它。示例的
  角色允许 SSM agent 的动作、在具名 profile 上的 Bedrock，以及一个备份前缀配一把
  KMS key。它对 IAM、EC2、Secrets Manager 和 Parameter Store 一律不允许。
- **存在机器上的登录凭据可被任何智能体读取。** 这包括 `gh auth login` 和
  `codex login`。通过角色使用 Bedrock 的 Claude Code 不存储任何机密。
- **museloop-server 只在回环地址上。** 通过 `ssh -L` 访问它。
- **机器用户没有 `sudo`，也不在 `docker` 组里。** 任何一条都会让每个智能体都变成 root。
- **root 永远不信任机器用户的 home。** `bootstrap.sh` 拒绝 home 里的检出目录或设置
  文件，也拒绝那里的符号链接。

完整清单见示例的[设计说明](../examples/remote/ec2/README.md#design-notes)。

## 常见问题

**为什么不干脆让笔记本一直开着？**
重启照样会发生：更新、崩溃、电量耗尽。有了机器，笔记本重启就不是个事，因为 herdr 会
自己重连。

**我的笔记本必须一直开着吗？**
不用。只有 herdr 窗口和任何仪表盘隧道会在它睡着时断开。智能体照常运行。

**重启 museloop-server 会杀掉我的智能体吗？**
不会。窗格属于 `herdr-museloop` 单元。重启 herdr 倒是会终结窗格。

**我能在机器上用 tmux 后端吗？**
能。第一次运行前设 `ATTACH_MODE=tmux`，并在 SSH 条目里用 `User museloop-tmux`。见示例的
tmux 模式。本指南用的是 herdr 模式。

**我能保留笔记本上的路径，比如 `/Users/<you>` 吗？**
能。如果你的工具包、提示词或记忆里存着笔记本的绝对路径，就设
`BOX_HOME=/Users/<you>` 和 `DATA_MOUNT=/Users/<you>`。用户仍然可以是 `museloop-herdr`。

**为什么叫 `museloop-herdr`？**
这是我们的建议：一个能说明这个用户是干什么的名字，这样本指南里的命令在任何机器上
都能用。示例接受 `BOX_USER` 里的任意名字。

**哪些区域和 CPU 可以用？**
示例是按悉尼和 arm64（Graviton）配的，用 Ubuntu 24.04。`bootstrap.sh` 拒绝在其他任何
操作系统上运行。在别的区域，要改 role、Claude Code 设置和 museloop 的 `model_tiers`
里的模型 id。

**让智能体在那里运行安全吗？**
没有开放端口，角色也很窄。但智能体可以读取机器用户拥有的任何东西，也能使用实例角色。
把两者都收窄。

**我手动跑的某个 `museloop` 命令自己起了个 herdr。这有问题吗？**
可能有。如果 herdr 没在跑，`museloop` 会自己起一个，没有干净的启动流程。出过问题之后，
跑 `museloop` 之前先检查 `systemctl is-active herdr-museloop`。在机器用户的
`~/.aws/museloop/settings.json` 的 `terminal` 对象里设 `"herdr_auto_start": false`。
这需要一个包含 #1411 的 `MUSELOOP_REF`。

**herdr 说机器连不上。**
跑 `ssh museloop-box true`。可能是机器停机了，你的 AWS 登录过期了
（`aws sso login --profile <profile>`），或者 `session-manager-plugin` 程序太旧。

**我的 Session Manager shell 没有 `sudo`。**
"Run As" 大概是开着的。管理员步骤用 Run Command（第 3 步）。

## 接下来

`museloop remote add`、`list`、`check` 和 `remove` 现在就有了；见
[远程 CLI 参考](remote-cli.md)。下面这些项目在 issue
[#1385](https://github.com/musey168/museloop/issues/1385) 里仍然是**提案**。它们还不存在，
本指南也不依赖它们：

- `museloop remote connect`：在你同意的前提下，把 AWS 登录、SSH 密钥、固定的主机密钥
  和 SSH 配置都替你做好。
- 第 2 步的一份可选 CloudFormation 模板。

想做什么，去 #1385 里说。

## 相关

- [`examples/remote/ec2/`](../examples/remote/ec2/README.md)：本指南所基于的示例。
  [`AGENT-SETUP.md`](../examples/remote/ec2/AGENT-SETUP.md) 是写给智能体照着做的版本。
- [museloop 里的 herdr](herdr.md) 与 [tmux](tmux.md)。
- #1316：示例的 PR。#1310：它的 issue。#1238：Kubernetes 上的远程操控。
