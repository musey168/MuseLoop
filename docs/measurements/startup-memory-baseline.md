# 启动与常驻内存基线（票 #8）

测的是 MuseLoop 桌面 App 这条链路：真打包产物、真拉起、真采样。数字全部来自实跑，不 mock。

## 1. 测法

基准分两半：App 侧的探针（app/Sources/MuseLoop/StartupProbe.swift）报内部里程碑与自己的
常驻内存，检查（app/Checks/StartupPerfChecks.swift）在外面独立采一遍 RSS 做交叉验证，
脚本（scripts/startup-perf.sh）负责重复跑与汇总。

跑法：

~~~bash
scripts/startup-perf.sh 3      # 同一组输入重复 3 轮，输出轮次摘要
~~~

每轮做的事：

1. 用票 #2 的打包脚本（scripts/package-app.sh）打好的 MuseLoop.app；
   没有产物时脚本会先自动打一个；
2. 直接拉起 MuseLoop.app/Contents/MacOS/MuseLoop --startup-probe（子进程，不经
   LaunchServices，测的是 App 自己冷启动的真实成本）；
3. App 侧探针记三件事：
   - 进程里第一行用户代码（App.init 入口）的时刻；
   - applicationDidFinishLaunching 的时刻（App 启动完成、菜单栏状态项装好）；
   - 第一个可见窗口出现在屏幕上的时刻；
4. App 侧探针按 100 ms 间隔采自己的 phys_footprint，静置 10 秒；
5. 检查侧同时用 ps -o rss= 每 250 ms 采一遍外部 RSS；
6. App 打印一行 MUSELOOP_STARTUP_PROBE_JSON:{...} 后自己退出，检查解析它并写
   .build/perf-startup/run-N.json。

口径定义：

| 指标 | 口径 |
|---|---|
| 启动耗时 | 从调用 Process.run() 前一刻，到 App 的 applicationDidFinishLaunching 为止的墙钟时长。两边用同一个 CFAbsoluteTimeGetCurrent 时钟，含进程创建与 dyld 加载 |
| 窗口可见耗时 | 从进程拉起到第一个可见窗口出现在屏幕上 |
| 常驻内存 | App 自己报的 phys_footprint（Mach task_info 的 TASK_VM_INFO），窗口出现后每 100 ms 采一次，给中位数、最小值、峰值 |
| 外部 RSS | 检查侧用 ps -o rss= 采的常驻集大小，用来交叉验证上面的数字 |

真实依赖不在场时显式 SKIP，不算失败：找不到打包产物 → SKIP；App 起不来、探针没输出 → SKIP
并写清原因。

## 2. 首组数字

机器：MacBook Air（M 系列，8 GB，8 核），macOS 26.2（Darwin 25.2.0），cao-server 2.5.5，
herdr-core 0.1.23，codex-cli 0.178.0。2026-12-17 晚，同一台机器连跑 3 轮
（scripts/startup-perf.sh 3），静置时长 10 秒。

### 2.1 三个主指标

| 指标 | 第 1 轮 | 第 2 轮 | 第 3 轮 | 中位 |
|---|---|---|---|---|
| 启动耗时 | 73.8 ms | 73.8 ms | 81.0 ms | 73.8 ms |
| 窗口可见耗时 | 106.1 ms | 105.8 ms | 108.4 ms | 106.1 ms |
| 常驻内存 中位 | 14.77 MB | 14.72 MB | 14.70 MB | 14.72 MB |
| 常驻内存 最小 | 14.36 MB | 13.95 MB | 13.52 MB | 13.95 MB |
| 常驻内存 峰值 | 14.78 MB | 14.74 MB | 14.80 MB | 14.78 MB |
| 外部 RSS 中位 | 73.3 MB | 73.3 MB | 73.3 MB | 73.3 MB |

波动解释：

- 启动耗时三轮差 7.2 ms（约 10%）：第 3 轮机器上同时有别的构建，App 抢不到 CPU。
  中位数 73.8 ms 与最小值只差 0.01 ms，属于可解释范围。
- 常驻内存中位三轮差 0.07 MB（0.5%）；最小值差 0.84 MB，差在「采样落在哪一次分配之后」，
  峰值只差 0.06 MB。
- 外部 RSS 三轮几乎完全一致（73.28–73.34 MB）。

### 2.2 冷启动的那一轮

同一组输入在**刚编译完**之后第一次跑，第 1 轮明显偏高：

| 轮次 | 启动耗时 | 窗口可见 | 常驻内存 中位 |
|---|---|---|---|
| 冷（编译后第一轮） | 234.8 ms | 266.9 ms | 14.70 MB |
| 冷（第 2 轮） | 86.7 ms | 113.9 ms | 14.63 MB |
| 冷（第 3 轮） | 76.6 ms | 106.1 ms | 14.63 MB |

差在二进制刚写盘、还没进页面缓存：App 头 200 ms 要从磁盘把 Mach-O 读进来。
**对比性能数字时请用热的那一组**（脚本每次都会先构建一次 runner，构建完再跑第一轮，
所以第 1 轮就是热的）。

### 2.3 原始数据

每轮原始数字在 .build/perf-startup/run-N.json（路径由 MUSELOOP_STARTUP_JSON 指定）。

## 3. 实测出来的约束（别再重复踩）

1. **「Item-0」不是主窗口的标题，是菜单栏状态项窗口的标题。**
   主窗口（SwiftUI 场景 id 是 `main`）的标题就是 MuseLoop；状态栏那一项的
   `NSStatusBarWindow` 默认叫「Item-0」，它成为 key window 时，菜单栏里的应用名与
   窗口菜单里显示的就是这个名字。已修：主窗口标题在 `MainWindow.title` 一处定死，
   状态栏窗口标题也改成同一个值；`--window-check` 会读出主窗口的真实标题并断言。
   按标题找主窗口仍然不可靠（状态栏窗口也可能叫 MuseLoop），找窗口要按标识 `main`。
2. **RSS 比 phys_footprint 大一个数量级（73 MB 对 15 MB）不是 bug。** RSS 把
   Swift 运行时、SwiftUI、Metal 这些共享页全算进来；phys_footprint 只算这个进程
   真正独占的物理页。报「App 占多少内存」用 phys_footprint，RSS 只能当参考。
3. **别用「窗口可见」当唯一里程碑。** 窗口出现（106 ms）晚于 applicationDidFinishLaunching
   （74 ms）约 32 ms；但窗口里第一屏内容还要再等 codex 检测与 daemon 探活，
   这段没有单独计时。
4. **直接跑二进制就够，不要用 open。** open 走 LaunchServices，多一层系统开销，
   测不出 App 自己的成本。本基准直接 Process.run() 拉二进制。

## 4. 边界与风险

- 数字绑定在这台机器、这版 macOS（26.2）、这版 cao-server（2.5.5）、这版 codex-cli（0.178.0）、
  provider codex 的组合上。换环境要重测。
- 测的是「App 冷启动到启动完成」和「空闲 10 秒的常驻内存」两件事。
  空闲期间没有打开终端视图、没有接 CAO session，所以这组内存是**最小可用状态**的数字；
  真实使用中打开终端流、列表、记忆页之后会更高，本票没有覆盖那些场景。
- 静置时长默认 10 秒（MUSELOOP_STARTUP_IDLE_SECONDS 可改）。更长的静置能看到
  内存继续爬升，但当前 App 没有定时器之外的周期性重活，10 秒足够看出稳态。
- App 的 --startup-probe 只在带这个参数时生效，不影响正常启动路径。
