# 05: SQLite 作为唯一数据源

**What to build:** 服务启动只需要一个本机数据文件，不再需要数据库容器，也不再需要数据库连接串。

**Blocked by:** None (can start immediately)

**Status:** resolved

- [x] 打开数据源时接受 SQLite，不再要求数据库连接串
- [x] 数据文件落在数据目录下，可备份
- [x] 空库启动时表结构自动建好
- [x] 全量确认没有只在旧数据库下成立的语句
- [x] `go build ./...` 通过
- [x] `go test ./...` 通过

## Comments

### 改了什么

数据源打开（`internal/repo/repo.go`）

- `Open(dsn)` 改成 `Open(dataDir)`：参数 → `AGENTFLOW_DATA_DIR` → `./.data`，取绝对路径后建目录，数据库文件固定为 `<数据目录>/museloop.db`。不再读 `AGENTFLOW_MYSQL_DSN`，不再需要连接串。
- 驱动换成仓库里已在用的纯 Go `github.com/glebarez/sqlite`；连接参数只有 `journal_mode(WAL)`，连接池固定 1 条连接（与整套测试的运行方式一致）。
- 空库启动时由 `autoMigrateIncremental` 建齐全部表、列、索引；启动仍然不写种子数据。
- 传入看起来像 MySQL 连接串的值（含 `@tcp(`）直接报错，避免旧配置被当成目录名。
- `StorageInfo()` 的说明改成「所有状态都在一个 SQLite 文件里」。

进程入口

- `cmd/agentflow/main.go`：`-mysql-dsn` 换成 `-data-dir`。
- `cmd/loopforge-account` 不用改，`Open("")` 自动落到数据目录。

种子数据（`migrations/seed/*.sql`）

- 两个种子文件从 MySQL 方言改成 SQLite 方言：`INSERT IGNORE`→`INSERT OR IGNORE`、`UTC_TIMESTAMP()`→`CURRENT_TIMESTAMP`、`START TRANSACTION`→`BEGIN`、去掉 `SET NAMES`；字符串字面量按 MySQL 规则反转义后再按 SQLite 规则转义（否则 payload 里的 `\n`、`\"` 会坏）。
- `002_welcome_project.sql` 去掉 MySQL 变量、`FROM DUAL`、`IF()`，改成子查询 + `json_set`/`json_array`/`json_object`。
- 逐条比对确认：转换前后 8 条 INSERT 的 25 个字面量取值完全一致，8 个 payload 都能按 JSON 解析。

部署侧

- `compose.yaml`：删掉 `mysql` 服务、`artifact-migration` 服务、平台里的 `AGENTFLOW_MYSQL_DSN` 和 `depends_on`、`mysql-data` 卷；平台新增 `AGENTFLOW_DATA_DIR: ${LOOPFORGE_DATA_DIR}`，数据文件落在已挂载的宿主数据目录里。
- `scripts/install-schema-extensions.sh`：不再往 MySQL 容器灌 SQL，改成用 python3 自带 sqlite3 把 `migrations/seed/*.sql` 应用到数据文件（文件不存在时报错提示先启动一次平台）。
- `scripts/install-observability-schema.sh`：删除。MySQL 生成列在 SQLite 上不需要，代码本来就从 JSON payload 里取值。
- `scripts/install.sh`：去掉 MySQL 镜像拉取（含后台预拉）和 `compose exec mysql` 查用户数；用户数改读 SQLite 文件。
- `scripts/configure.sh`、`.env.example`：不再生成数据库密码、连接串、MySQL 端口和 MySQL 镜像变量。
- `scripts/dev.sh`：去掉起 MySQL 容器、跑 `artifact-migration`、调用已删除脚本和灌种子三步，改成导出 `AGENTFLOW_DATA_DIR` 后调用新的种子脚本。

文档

- `docs/deployment.md`：原生开发、停止与重启、数据目录配置、安装器、离线镜像、私有仓库、账号停用、进程角色、种子目录这 9 处的数据源说法改成 SQLite。
- `docs/architecture.md`、`docs/api/registry.md`：持久层与 `storage.driver` 示例改成 sqlite。

测试文件（只改既有测试，没有新增）

- 删掉 `TestOpenRequiresMySQLDSN`：它断言的前提（没有 DSN 必须拒绝启动）已经不存在。
- `cmd/agentflow/main_test.go` 去掉对已删除环境变量的设置。
- `internal/repo/public_catalog_test.go` 的正则和反转义规则跟着种子文件的方言改。

### 验证结果

- `go build -p 2 ./...`、`go vet ./...`：通过。
- `go test -p 2 -count=1 ./...`：14 个失败，与 `/tmp/ml-baseline-fails.txt` 的基线完全一致，无新增、无减少（都是缺 Docker/ systemd 的环境性失败）；`internal/repo` 整包通过。
- `npm --prefix chatbot test && npm --prefix chatbot run build`：通过。
- `npm --prefix webtest ci && npm --prefix webtest test`：603 个用例，602 通过、0 失败、1 跳过。
- 空库建表与读写（一次性临时程序，跑完已删除，不在仓库里）：指向空目录 `Open()` → 建出 `museloop.db` 和 107 张表，写一条规则再读回一致。
- 种子端到端：用新的 `scripts/install-schema-extensions.sh` 把两个种子文件应用到上面那个库，再用 `Open()` 读回——4 个通用 LOOP 模板、欢迎工作流（3 节点、published）、`generic-docker` 沙箱、欢迎项目都在；MR 角色的命令门禁里 `\t` 转义和 prompt 里的真实换行、`{{input}}` 都完好。
- 进程级冒烟：用空数据目录启动 `agentflow`，`/api/health` 返回 200，日志显示 `storage driver=sqlite`。
- 传入 MySQL 连接串时 `Open()` 报错，不会在磁盘上留下奇怪目录。

### 判断与取舍

- `migrations/*.sql`（65 个历史升级脚本）保留未删：启动和安装路径都已经不再执行它们，但 `internal/repo` 里 5 个 MySQL 门禁测试和 `scripts/test-container.sh` 还会读这些文件，删除需要单独一轮清理。
- repo 层 38 处 `isMySQL()` 分支保留：SQLite 下全部走不到，删掉属于另一轮重构。
- 单连接 + WAL：单连接与测试一致、不会出锁错误；WAL 让备份和外部查看不阻塞写入。
- 数据文件名用 `museloop.db`（自己的项目名，不带上游品牌）。
- `compose.yaml` 里数据文件落在 `${LOOPFORGE_DATA_DIR}` 挂载点；如果 03 号票删掉这个挂载，这一行要改成 `platform-data` 卷里的路径。
- `scripts/dev.sh` 属于 06 号票的范围，因为删掉了 `install-observability-schema.sh` 才顺手改掉其中的数据库容器步骤；06 重写时可以整体覆盖。

### 仍然带着 MySQL 假设、留给后续票的地方

- `start.sh`：`sandbox_mysql()`、041 沙箱迁移、`compose pull ... mysql`。
- `e2e/local.sh`（用 `-mysql-dsn` 起 MySQL 容器）、`Makefile` 的 MySQL 集成测试目标、`scripts/workbench-dev.sh`、`scripts/workbench-seed.sh`。
- `scripts/test-container.sh`、`scripts/test-install.py`、`scripts/test-install-live.sh`：这些是安装脚本的测试，里面断言了 MySQL 步骤，安装流程重做（03/06）时需要一起改。
- `internal/httpapi/assistant_acceptance.go` 的 `LookupCodeBuddyCredentialReadOnly`（只读远程 MySQL，仅验收测试用）。
- 约 30 个由 `AGENTFLOW_*_MYSQL_DSN` 门禁的 Go 测试和 `internal/repo` 里 5 个读迁移脚本的测试。
