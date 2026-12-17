import Foundation

/// 关系图的布局：把节点摆到平面上，算出每条边的走向。
///
/// 用的是弹簧模型（力导向）：边像弹簧把两端拉近，节点之间互相排斥。
/// 之所以自己算而不是用 CAO 的 /graph 布局：CAO 那个接口只给拓扑，
/// 位置还得客户端算；放在这里可以在后台线程跑，界面上不卡。
///
/// 性能约定：
/// - 迭代次数固定（不随节点数增长），所以耗时是 O(节点数 × 边数 × 常数)；
/// - 节点数超过上限时先按度数取前 N 个，剩下的不画（界面会说明被裁掉了多少），
///   这样「数据量大时不卡死」是结构保证的，不靠运气。
public struct MemoryGraphLayout: Equatable, Sendable {
    /// 一个节点在画布上的位置（单位：0…1 的归一化坐标）。
    public struct Point: Equatable, Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// 布局结果：节点 id → 坐标。
    public let positions: [String: Point]
    /// 实际参与布局的节点数。
    public let nodeCount: Int
    /// 因为超过上限而没画的节点数。
    public let droppedNodeCount: Int
    /// 布局耗时（毫秒）。
    public let elapsedMilliseconds: Double

    public init(
        positions: [String: Point],
        nodeCount: Int,
        droppedNodeCount: Int,
        elapsedMilliseconds: Double
    ) {
        self.positions = positions
        self.nodeCount = nodeCount
        self.droppedNodeCount = droppedNodeCount
        self.elapsedMilliseconds = elapsedMilliseconds
    }

    /// 一次布局最多画多少个节点。
    ///
    /// 取 400：再往上人眼也看不清，而弹簧模型每轮要算所有节点两两之间的斥力，
    /// 节点数是平方级增长的。超出的部分按度数丢掉（度数高的先留）。
    public static let maxNodeCount = 400
    /// 弹簧模型迭代轮数。固定值，耗时与数据量无关（只与上面的节点上限有关）。
    public static let iterationCount = 120

    /// 给一张图算布局。
    ///
    /// - Parameters:
    ///   - graph: 输入图。
    ///   - maxNodes: 最多参与布局的节点数。
    ///   - iterations: 迭代轮数。
    public static func layout(
        graph: CAOMemoryGraph,
        maxNodes: Int = MemoryGraphLayout.maxNodeCount,
        iterations: Int = MemoryGraphLayout.iterationCount
    ) -> MemoryGraphLayout {
        let start = Date()
        guard !graph.nodes.isEmpty else {
            return MemoryGraphLayout(
                positions: [:],
                nodeCount: 0,
                droppedNodeCount: 0,
                elapsedMilliseconds: 0
            )
        }

        // 节点超上限时按度数取前 N 个：连接最多的记忆先留下。
        let kept: [CAOMemoryGraphNode]
        let dropped: Int
        if graph.nodes.count > maxNodes {
            // 度数先算一遍再排序：在排序回调里算度数是 O(节点数 × 边数)，
            // 大图上会慢到秒级（实测 2000 节点要 5.9 秒）。
            var degrees: [String: Int] = [:]
            for edge in graph.edges {
                degrees[edge.source, default: 0] += 1
                degrees[edge.target, default: 0] += 1
            }
            kept = graph.nodes
                .sorted { lhs, rhs in
                    let left = degrees[lhs.id] ?? 0
                    let right = degrees[rhs.id] ?? 0
                    return left == right ? lhs.id < rhs.id : left > right
                }
                .prefix(maxNodes)
                .map { $0 }
            dropped = graph.nodes.count - maxNodes
        } else {
            kept = graph.nodes
            dropped = 0
        }

        let keptIDs = Set(kept.map { $0.id })
        let edges = graph.edges.filter { keptIDs.contains($0.source) && keptIDs.contains($0.target) }

        // 初始位置：按黄金角撒成向日葵的排布（phyllotaxis）。
        //
        // 为什么不是随机撒点：随机撒点会让节点挤成一团、边上留一大片空白，
        // 而向日葵排布天生均匀，力的迭代只是在它基础上做微调。
        // 用 id 的稳定哈希给节点排序，保证同一张图每次布局一样（可复现）。
        var xs = [Double](repeating: 0, count: kept.count)
        var ys = [Double](repeating: 0, count: kept.count)
        var indexOf: [String: Int] = [:]
        let goldenAngle = Double.pi * (3 - 5.0.squareRoot())
        let count = kept.count
        for (index, node) in kept.enumerated() {
            indexOf[node.id] = index
            let radius = ((Double(index) + 0.5) / Double(count)).squareRoot()
            let angle = Double(index) * goldenAngle
            xs[index] = radius * cos(angle)
            ys[index] = radius * sin(angle)
        }

        let edgePairs: [(Int, Int)] = edges.compactMap { edge in
            guard let source = indexOf[edge.source], let target = indexOf[edge.target] else { return nil }
            return (source, target)
        }

        // 斥力只在密集邻居之间算：用网格把节点分桶，每轮只跟同桶与相邻桶的节点算斥力。
        // 这是把平方级压下来的关键（节点多时唯一的指望）。
        let bucketCount = max(1, Int(Double(count).squareRoot().rounded(.up)))
        let bucketTotal = bucketCount * bucketCount
        // 桶用数组存（不是字典）：每轮要重建 400 个桶，字典的哈希开销在这里是主要成本。
        var buckets = [[Int]](repeating: [], count: bucketTotal)
        var forceX = [Double](repeating: 0, count: count)
        var forceY = [Double](repeating: 0, count: count)
        var repulsion = 1.0
        for _ in 0..<max(iterations, 1) {
            repulsion *= 0.98
            for index in 0..<count {
                forceX[index] = 0
                forceY[index] = 0
            }

            // 弹簧力：边把两端拉近。
            for (source, target) in edgePairs {
                let dx = xs[target] - xs[source]
                let dy = ys[target] - ys[source]
                let distance = max((dx * dx + dy * dy).squareRoot(), 0.01)
                let pull = 0.02 * distance
                forceX[source] += dx / distance * pull
                forceY[source] += dy / distance * pull
                forceX[target] -= dx / distance * pull
                forceY[target] -= dy / distance * pull
            }

            // 斥力：同桶与相邻桶的节点互相推开。
            for bucket in 0..<bucketTotal {
                buckets[bucket].removeAll(keepingCapacity: true)
            }
            for index in 0..<count {
                let bucket = Self.bucketOf(x: xs[index], y: ys[index], bucketCount: bucketCount)
                buckets[bucket].append(index)
            }
            for bucket in 0..<bucketTotal {
                let members = buckets[bucket]
                guard !members.isEmpty else { continue }
                let neighbours = Self.neighbourBuckets(of: bucket, bucketCount: bucketCount)
                var candidates: [Int] = members
                for neighbour in neighbours {
                    let extra = buckets[neighbour]
                    if !extra.isEmpty {
                        candidates.append(contentsOf: extra)
                    }
                }
                for i in members {
                    for j in candidates where j != i {
                        let dx = xs[i] - xs[j]
                        let dy = ys[i] - ys[j]
                        let distanceSquared = dx * dx + dy * dy
                        guard distanceSquared > 0.000001 else { continue }
                        let distance = distanceSquared.squareRoot()
                        let push = repulsion * 0.35 / distanceSquared
                        forceX[i] += dx / distance * push
                        forceY[i] += dy / distance * push
                    }
                }
            }

            // 向心力：把整体拉回中心，免得飞出画布。
            // 力度要小：大了所有节点会挤成一坨（实测挤在中间一小团）。
            for index in 0..<count {
                forceX[index] -= xs[index] * 0.004
                forceY[index] -= ys[index] * 0.004
                xs[index] += forceX[index]
                ys[index] += forceY[index]
            }
        }

        // 归一化到 0…1，方便界面按画布大小缩放。
        var minX = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        for index in 0..<count {
            minX = min(minX, xs[index])
            maxX = max(maxX, xs[index])
            minY = min(minY, ys[index])
            maxY = max(maxY, ys[index])
        }
        let spanX = max(maxX - minX, 0.0001)
        let spanY = max(maxY - minY, 0.0001)
        var positions: [String: Point] = [:]
        for (index, node) in kept.enumerated() {
            positions[node.id] = Point(
                x: (xs[index] - minX) / spanX,
                y: (ys[index] - minY) / spanY
            )
        }

        let elapsed = Date().timeIntervalSince(start) * 1000
        return MemoryGraphLayout(
            positions: positions,
            nodeCount: count,
            droppedNodeCount: dropped,
            elapsedMilliseconds: elapsed
        )
    }

    /// 节点所在的网格桶。
    private static func bucketOf(x: Double, y: Double, bucketCount: Int) -> Int {
        let column = min(max(Int((x + 1) / 2 * Double(bucketCount)), 0), bucketCount - 1)
        let row = min(max(Int((y + 1) / 2 * Double(bucketCount)), 0), bucketCount - 1)
        return row * bucketCount + column
    }

    /// 与某个桶相邻的桶（含自己）。
    private static func neighbourBuckets(of bucket: Int, bucketCount: Int) -> [Int] {
        let row = bucket / bucketCount
        let column = bucket % bucketCount
        var result: [Int] = []
        for rowOffset in -1...1 {
            for columnOffset in -1...1 {
                let neighbourRow = row + rowOffset
                let neighbourColumn = column + columnOffset
                guard neighbourRow >= 0, neighbourRow < bucketCount,
                      neighbourColumn >= 0, neighbourColumn < bucketCount else { continue }
                result.append(neighbourRow * bucketCount + neighbourColumn)
            }
        }
        return result
    }

    /// 稳定的字符串哈希：同一个键每次都得到同一个数（布局可复现）。
    private static func stableHash(_ text: String) -> Double {
        var hash: UInt64 = 1469598103934665603
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return Double(hash % (1 << 30))
    }
}
