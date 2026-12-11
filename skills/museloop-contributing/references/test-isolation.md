# 把测试和你自己的 museloop 状态隔开

**museloop-contributing** 技能的参考页，展开"测试上的坑"里那条讲"只有在装过 museloop 的
机器上才能过的测试"。下面这段围栏代码会被 `test/test_museloop_contributing_skill_accuracy.py`
执行，它断言的是这段代码的形状（子 shell、trap、顺序、清理），而不是它的转述 ——
 改的时候请保持逐字节一致。

- **碰到 museloop 自身状态的测试，可能只在你机器上能过。** 如果某条代码路径摸到了真实的
  数据库、配置目录或活着的会话，那么在一台装过 museloop 的开发机上它是绿的，在干净的
  runner 上是红的 —— 后者的表存在但是*空的*，症状是缺一行，而不是
  `sqlite3.OperationalError: no such table: terminals`。变数已经不是 schema 本身了：
  根目录的 `test/conftest.py` 在每个 session 里针对配置的 home 跑一次 `init_db()`，
  前提是那个 home 完全没有 schema（`_museloop_home_schema`，
  由 `test/test_isolated_home_has_schema.py` 把关），所以一次性的 `MUSELOOP_HOME_DIR`
  拿到的是空表而不是没有表。在 `-n` 下面是每个*worker 进程*一次，因为每个 xdist worker
  都是独立进程、各有各的 session —— 它们检查并创建的是同一个 home，所以检查和 `init_db()`
  都在 `$MUSELOOP_HOME_DIR/db/.test-schema-init.lock` 的排他 `flock` 下运行，
  没抢到锁的那些进程看到的是赢家建好的 schema，而不是 `table ... already exists`。
  显式 mock 掉 store/DB 那个接缝；测试某个服务函数时，看它*今天*调用了什么 ——
  一次 rebase 就能在你测试已经覆盖的路径里塞进一处新的、没被 mock 的数据库写入。
  验证方法是在一次性的 `HOME` **和**一次性的 `MUSELOOP_HOME_DIR` 下跑 ——
  只改 `HOME` 不够，因为 `constants.py` 优先用导出的 `MUSELOOP_HOME_DIR`，
  并从它推导出数据库和其余所有状态路径，所以你导出的那个绝对路径会让你继续用
  本来就该被排除掉的那个已初始化的 store：
  ```bash
  TMPH=$(mktemp -d)
  ( trap 'rm -rf "$TMPH"' EXIT              # cleans up on every path
    HOME="$TMPH" MUSELOOP_HOME_DIR="$TMPH/museloop" \
      uv run pytest test/path/to/test_x.py
    rc=$?                                   # not `status`: read-only in zsh
    echo "exit=$rc"                         # pytest's status, not rm's
    exit "$rc" )                            # ...and the block returns it too
  ```
  保持"trap 放在子 shell 里"这个形状，也把诊断输出留在子 shell *里面*。用
  `; rm -rf "$TMPH"` 清理会返回 `rm` 的状态而不是 pytest 的，于是失败的运行会报成功；
  换成 `&&` 能修好状态，但恰恰在你最想隔离的那些失败上把临时目录漏了出去。
  子 shell *之后*再跟一句 `echo "exit=$?"`，打印的数字是对的，可它自己就是这段块的
  最后一条命令，于是这段块返回 0，检查 `$?` 的脚本或 Agent 仍然把失败的运行读成通过。
