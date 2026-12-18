# 人工截图对比清单（票 #49）

复刻基准是 CAO Web UI 2.5.5（`<http://127.0.0.1:9889>`）。这份清单给在**有桌面会话**的机器上
的人工比对用：两边同时开着，用同一份数据，一个界面一个界面对。

## 一、为什么这份清单是人工做的

在当前这台机器（开发用的 worker 终端）上，MuseLoop 这样的 GUI 进程接不到窗口服务，
截屏拿不到画面。实测（2026-12-18，本票内做）：

    $ screencapture -x /Users/csb/Desktop/t49-shot.png
    $ sips -s format bmp t49-shot.png --out t49-shot.bmp && <采样像素>
    [((0, 0, 0), 12193)]      # 3420x2214 全图采样，唯一的颜色是纯黑

截屏成功、尺寸正常，但每个像素都是黑色：拿到的是没有窗口服务时的空桌面。
所以这半边**不做真截图，也不放任何生成图**，改成这份可执行的对比清单。

规矩：**没有窗口会话时生成的图片一律不算数**，不许用来交差。

## 二、在有桌面会话的机器上怎么操作

1. **装 App**（一台就够，不用两台）：

       cd /Users/csb/Desktop/museloop-app
       scripts/package-app.sh          # 产出 .build/package/MuseLoop.app
       open .build/package/MuseLoop.app

2. **起 CAO 的 Web UI**（它是 cao-server 自带的仪表盘，端口 `CAO_API_PORT`，默认 9889）：

       cao-server &                    # 或用 LaunchAgent 起的那个
       open http://127.0.0.1:9889

3. **用同一份数据**：两个界面连的是同一个 cao-server，所以 CAO session、terminal、profile、
   memory、flow、workflow 都是同一批。只有这样，差异才是界面差异，不是数据差异。
   数据不够时先补：
   - 起一个 CAO session，让列表里有 terminal（`cao session`）；
   - 跑一次 workflow，让运行列表和运行详情里有东西（`cao workflow run <name>`）；
   - 写几条 memory，让 memory 列表和关系图不空。

4. **摆窗口**：两个窗口都全屏，宽度一致，位置一致（一个在左，一个在右）。
   全屏 + 同一位置，截出来两张图才能直接叠着看。

5. **截图**（macOS）：

       # 整块屏幕
       screencapture -x -o shots/S01-home-cao.png

       # 只截某一个窗口：先点窗口，按组合键取窗
       screencapture -i -w shots/S01-home-cao.png

       # 只截某个区域：先量出区域
       screencapture -x -o -R 0,0,1440,900 shots/S01-home-cao.png

   需要「屏幕录制」权限：系统设置 → 隐私与安全性 → 屏幕录制。给「终端」或
   「screencapture」打开。第一次用会弹窗申请。

6. **命名与存放**：截图放到 `docs/reference/screenshots/`，成对命名：

       S01-home-cao.png        CAO Web UI
       S01-home-museloop.png   MuseLoop

   每对用同一个编号，编号与下表的屏号一致。

7. **记结论**：每屏在下面的表里填一行，结论只有三种：
   - **一致**：三维度都对得上；
   - **差异-接受**：有差异，但差异是原生形态带来的（文案品牌化、控件换成原生控件），记一句为什么接受；
   - **差异-待修**：要改，记到 [ui-checklist-gaps.md](ui-checklist-gaps.md) 的 B 表里。

## 三、比哪三点

每个界面都按这三点看，缺哪一点都算没比完：

| 维度 | 看什么 | 判据 |
| --- | --- | --- |
| 布局 | 元素的位置与层级、区域划分、滚动范围、空态与错误态放在哪 | 同类信息在两边都能一眼找到；密度可以不同，信息不能缺位 |
| 交互 | 按钮在哪、危险操作怎么确认、输入框怎么收、键盘能不能走完主流程 | 同样一件事的操作步数不多于 CAO；确认这一步两边都有 |
| 状态语义 | 同一状态两边的文案、颜色含义、加载 / 空 / 失败三态 | 状态词能对上（如 CAO 的 Completed 与 MuseLoop 的「完成」是同一个意思）；失败时两边都给出原因，不出现空白 |

## 四、逐屏清单

| 屏号 | MuseLoop 界面（在哪点进去） | CAO Web UI 对应界面 | 必比的三点 | 备注 |
| --- | --- | --- | --- | --- |
| S01 | 会话列表（首页第一块） | Home 的 session / terminal 列表 | 布局：一层 session 一层 terminal；交互：点 terminal 进详情；状态：每个 terminal 的原生状态词 | 复刻基准 `components/DashboardHome.tsx` |
| S02 | 终端实时画面（会话列表里点一个 terminal） | Home / Agents 页里的内联终端 | 布局：身份行 + 画面；交互：能输入能改尺寸；状态：断线时说清为什么连不上 | 复刻基准 `components/TerminalView.tsx` |
| S03 | 收件箱（terminal 详情里的收件箱） | `components/InboxPanel.tsx` | 布局：状态过滤 + 列表 + 发送框；交互：手动发一条；状态：未读标记、投递状态 | |
| S04 | Profile 列表（Profile 页签） | Profiles 页 | 布局：按来源分组；交互：搜索、装模板、新建；状态：空态与错误态 | |
| S05 | Profile 编辑弹窗 | `components/ProfileEditorModal.tsx` | 布局：说明区在上、原文在下；交互：改说明或参数后写回原文；状态：校验错误按 path 指到字段 | |
| S06 | 新建 profile（Profile 页签 → 新建） | `components/ProfileCreateModal.tsx` | 布局：从模板装 / 手写两块；交互：装模板后能改；状态：校验汇总 | 与 B3 的缺口一起看 |
| S07 | 记忆列表（记忆页签） | Memory 页的列表 | 布局：作用域与类型过滤 + 搜索 + 列表；交互：搜索；状态：空态 | 与 B5 的缺口一起看 |
| S08 | 记忆关系图（记忆页签 → 关系图） | `components/MemoryGraphView.tsx` | 布局：节点与边；交互：点节点读正文、拖动画布；状态：没有节点时的说法 | 与 B5 的缺口一起看 |
| S09 | 插件（插件页签） | Plugins 页 | 布局：校验来源 + 已装插件两块；交互：校验、删除；状态：删除前列出受影响的 session | |
| S10 | 设置（设置页签） | Settings 页 | 布局：三块目录各自保存；交互：改完保存；状态：保存失败把原因摆在上面 | |
| S11 | flow（flow 页签） | Flows 页 | 布局：一行一个 flow；交互：启用 / 停用 / 立即运行；状态：动作失败的原因 | 与 B4 的缺口一起看 |
| S12 | workflow 列表与运行（workflow 页签） | Workflows 页的 Home | 布局：定义一行、运行一行；交互：运行、删除、详情；状态：审批待办的提示 | 与 B10 的缺口一起看 |
| S13 | 运行详情（运行列表 → 详情） | `components/workflow/RunDetail.tsx` | 布局：运行状态在上、步骤在下；交互：看每步输出与失败原因；状态：失败原因的原文与种类 | 与 B9 的缺口一起看 |
| S14 | 事件时间线（等票 #30 合并后再截） | `components/workflow/WorkflowTimeline.tsx` | 布局：事件序列 + 拖动条；交互：播放、暂停、单步；状态：缺口用阴影段标出 | 依赖 A4 |
| S15 | workflow 编辑器（等票 #34 合并后再截） | `components/workflow/WorkflowBuilder.tsx` | 布局：表单在左、YAML 与流程图在右；交互：校验、保存；状态：校验错误 | 依赖 A6 |
| S16 | 分屏工作区（等票 #15 合并后再截） | `components/WorkspacePanel.tsx` | 布局：1/2/4 分屏；交互：关页签不杀 terminal；状态：离屏变状态的提醒 | 依赖 A1 |
| S17 | 输出查看器（等票 #16 合并后再截） | `components/OutputViewer.tsx` | 布局：最近 / 全部两种模式；交互：复制；状态：加载中 | 依赖 A2 |
| S18 | fleet（fleet 页签） | Home 里的 fleet 卡片 | 布局：概况 + worker 列表；交互：展开看详情；状态：没有 fleet 时的说法 | 必须在真集群上点，见第七节 E1 |
| S19 | 计划审批（workflow 页签的审批区） | `components/workflow/PlanApprovalForm.tsx` | 布局：待批计划一块；交互：批准或拒绝；状态：批准结果 | |
| S20 | 系统页（系统页签） | 没有对应界面 | 不比 | MuseLoop 独有：CAO 命令行独有能力在这页，比不了。系统页里的 CAO health 面板要连着真 cao-server 看，见第七节 E3 |

## 五、记录表

截图比完填这张表，随本文件一起提交：

| 屏号 | CAO 截图 | MuseLoop 截图 | 布局 | 交互 | 状态语义 | 结论 | 差异说明 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| S01 | S01-home-cao.png | S01-home-museloop.png | 一致 | 一致 | 一致 | 一致 | |

## 六、这张清单不管什么

- 不比配色与图标：规格写明视觉与文案用 MuseLoop 品牌，CAO 的配色不算差异。
- 不比浏览器专属行为：URL 路由、token 片段、localStorage（MuseLoop 的对应物是 App 状态）。
- 不比 CAO 里没有的能力：系统页、执行与文件、machine 管理、模板页是 MuseLoop 独有的。

## 七、两条环境绑定的证据缺口（票 #54 关闭时承诺，2026-12-18 记）

这两条在开发机（没有窗口会话、没有 broker、没有集群）上怎么点都点不出来，
所以它们不算「还没做」，而是**证据缺口**：代码在，结论得在特定环境里点一次才算数。
这两条是票 #54 关闭时承诺补的，别跟清单里的「部分复刻」混着看。

| 编号 | 缺口 | 为什么在这台机器上点不出来 | 要在什么环境里点 | 要记下来的证据 |
| --- | --- | --- | --- | --- |
| E1 | fleet 概况与 worker 列表要逐字段复核一遍 | 本机没配 broker，`GET /fleet/status` 直接回 503，界面上只有「读不到」这一态，字段一个都验不了 | 有 worker 的真集群（broker 起着，至少一个 worker 在线） | fleet 页签的截图 + 概况与 worker 列表的逐字段对照表：每个字段在 CAO 与 MuseLoop 两边的值，标「一致 / 差异-接受 / 差异-待修」 |
| E2 | App 侧 `cao agent assign` / `handoff` 要真起一次 worker | 这台机器上没有窗口会话，App 起不来，worker 也起不来；只做过接口层的自检，不算数 | 有桌面会话的机器（能开 App、能起 cao-server 与 worker） | 一次真的 assign 与一次 handoff 的截图：worker 起来后的状态、在 App 里看到的 worker 列表、以及两边行为是否一致 |

E1、E2 点完之前，下面这两行结论只能算「代码层对得上」：

- `components/FleetStatusCard.tsx`、`components/FleetWorkers.tsx`（清单里判「已复刻」）：只核过代码与接口口径，
  真集群上的字段值没点过。
- `components/AgentPanel.tsx` 里的派工与交接路径：接口调用与回调在代码里，真实会话没跑过。

另有一条同类但已在清单里记着的：系统页的 CAO health 面板（`components/HealthCard.tsx`）
要在连着真 cao-server 的机器上点一次，看逐组件探针是不是与服务端返回一致（清单里的 S20 一行指到这里）。
