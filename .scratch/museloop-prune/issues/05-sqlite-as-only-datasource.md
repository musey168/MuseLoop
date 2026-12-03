# 05: SQLite 作为唯一数据源

**What to build:** 服务启动只需要一个本机数据文件，不再需要数据库容器，也不再需要数据库连接串。

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] 打开数据源时接受 SQLite，不再要求数据库连接串
- [ ] 数据文件落在数据目录下，可备份
- [ ] 空库启动时表结构自动建好
- [ ] 全量确认没有只在旧数据库下成立的语句
- [ ] `go build ./...` 通过
- [ ] `go test ./...` 通过
