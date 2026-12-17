# 记忆关系图的布局实测（票 #26）

测什么：关系图的节点多时，布局要算多久、界面会不会卡。
样本是真数据加一张构造的大图，跑的是真实布局代码
（`app/Sources/MuseLoopKit/Backend/MemoryGraphLayout.swift`）。

## 怎么复现

    # 四条检查（真 cao-server + 真记忆数据）
    swift run --package-path app --scratch-path .build MuseLoopChecks --memory-graph

    # App 进程真跑：拼图、布局、点节点读正文
    swift run --package-path app --scratch-path .build -c release MuseLoop --memory-graph-check
    swift run --package-path app --scratch-path .build -c release MuseLoop --memory-graph-ui-check

    # 把关系图那一页真的渲染成位图，数像素
    swift run --package-path app --scratch-path .build -c release MuseLoop --memory-graph-render-check

## 实测数字

本机（Mac，release 构建，2026-12-17）：

| 场景 | 规模 | 耗时 |
|---|---|---|
| 真实记忆数据 | 28 个节点 / 1 条关系 | 布局 1 ms |
| 真实记忆数据（拼图 + 布局 + 读正文） | 28 个节点 | 整条链路 < 1 s |
| 构造的大图 | 2000 个节点 / 4000 条边 | 裁到 400 节点后布局 46 ms（release）、643 ms（debug） |

## 卡不卡是怎么保证的

不是靠运气，是三条结构约束：

1. **节点上限**：布局最多画 400 个节点，超出的按度数丢掉（界面会说明丢了多少）。
2. **迭代次数固定**：120 轮，不随数据量增长。
3. **斥力用网格分桶**：只跟相邻桶的节点算斥力，不是两两算，所以不是平方级。

再加上界面这一层：

- 一次 `Canvas` 画完所有边与节点，不是每个节点一个 SwiftUI 视图；
- 布局在后台线程算，算完才回主线程；
- 节点的度数在拼图时算好存下（界面每帧要用，现算就是 O(节点数 × 边数)）；
- 标签做防重叠处理，节点多时只标放得下的那些。

## 对比：为什么没用 CAO 的 `GET /graph/memory`

那个接口在服务端要跑 wiki-lint 检测器。实测冷启动 60 秒，
CAO 自己的注释写的是典型 30 秒、高负载可到 148 秒（`graph/cache.py`），
而且它的节点集合来自 wiki 索引，与 `GET /memory` 的列表并不总是同一批。

这里用「`GET /memory` 列表 + `GET /memory/relationships` 关系」自己拼图：

- 节点与列表严格一致（同一个接口、同一批条目）；
- 秒开（不跑 lint）；
- 边的类型（relates_to / contradiction / supersedes）与服务端图投影一致，
  因为服务端投的边也是从同一个关系存储读的。

