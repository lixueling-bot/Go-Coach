import Foundation

/// 完整围棋规则引擎（支持 19/13/9 路、提子、禁自杀、Zobrist 全局同形/打劫校验、历史手数跳转与分支截断）
public final class GoBoardEngine {
    public struct BoardSnapshot: Equatable {
        public let grid: [IntersectionState] // length = size * size
        public let nextPlayer: StoneColor
        public let blackCaptures: Int        // 黑方提掉的白子数
        public let whiteCaptures: Int        // 白方提掉的黑子数
        public let zobristHash: UInt64
        public let lastMove: GoAction?
        public let consecutivePasses: Int
    }

    public let size: Int
    public let initialStones: [(StoneColor, BoardPoint)]

    /// 所有着法记录（1-indexed: moves[0] 对应第 1 手）
    public private(set) var moves: [MoveRecord] = []
    /// 每个手数对应的完整盘面快照（snapshots[0] 为初始空盘/让子盘，snapshots[k] 为第 k 手后的盘面）
    public private(set) var snapshots: [BoardSnapshot] = []
    /// 当前浏览/对弈所处手数（0...moves.count）
    public private(set) var currentTurn: Int = 0

    /// Zobrist 随机表（确定性种子，确保每次运行哈希稳定）
    private let zobristBlack: [UInt64]
    private let zobristWhite: [UInt64]

    public init(size: Int = 19, initialStones: [(StoneColor, BoardPoint)] = []) {
        self.size = size
        self.initialStones = initialStones

        // 生成确定性 SplitMix64 Zobrist 哈希表
        var state: UInt64 = 0x9E3779B97F4A7C15 ^ UInt64(size)
        func nextRandom() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        let cellCount = size * size
        var zb = [UInt64](repeating: 0, count: cellCount)
        var zw = [UInt64](repeating: 0, count: cellCount)
        for i in 0..<cellCount {
            zb[i] = nextRandom()
            zw[i] = nextRandom()
        }
        self.zobristBlack = zb
        self.zobristWhite = zw

        // 构建初始快照
        var grid = [IntersectionState](repeating: .empty, count: cellCount)
        var hash: UInt64 = 0
        for (color, pt) in initialStones {
            guard pt.x >= 0 && pt.x < size && pt.y >= 0 && pt.y < size else { continue }
            let idx = pt.y * size + pt.x
            grid[idx] = .stone(color)
            hash ^= (color == .black ? zb[idx] : zw[idx])
        }

        // 若有多个初始让子（仅黑子），则按围棋惯例白棋先行
        let allBlackHandicap = !initialStones.isEmpty && initialStones.allSatisfy { $0.0 == .black }
        let firstPlayer: StoneColor = allBlackHandicap ? .white : .black

        let initialSnapshot = BoardSnapshot(
            grid: grid,
            nextPlayer: firstPlayer,
            blackCaptures: 0,
            whiteCaptures: 0,
            zobristHash: hash,
            lastMove: nil,
            consecutivePasses: 0
        )
        self.snapshots = [initialSnapshot]
        self.currentTurn = 0
    }

    // MARK: - 只读查询

    public var currentSnapshot: BoardSnapshot {
        snapshots[currentTurn]
    }

    public var nextPlayer: StoneColor {
        currentSnapshot.nextPlayer
    }

    public var isGameOverByPasses: Bool {
        currentSnapshot.consecutivePasses >= 2
    }

    public var totalMoves: Int {
        moves.count
    }

    public func stone(at point: BoardPoint) -> StoneColor? {
        guard point.x >= 0 && point.x < size && point.y >= 0 && point.y < size else { return nil }
        return currentSnapshot.grid[point.y * size + point.x].color
    }

    /// 获取截至当前手数为止的着法列表（传给 KataGo Analysis Engine）
    public func movesUpToCurrentTurn() -> [(StoneColor, GoAction)] {
        guard currentTurn > 0 else { return [] }
        return moves.prefix(currentTurn).map { ($0.color, $0.action) }
    }

    /// 返回当前棋盘尺寸对应的星位坐标
    public var starPoints: [BoardPoint] {
        switch size {
        case 19:
            let coords = [3, 9, 15]
            return coords.flatMap { y in coords.map { x in BoardPoint(x: x, y: y) } }
        case 13:
            let corners = [3, 9]
            var pts = corners.flatMap { y in corners.map { x in BoardPoint(x: x, y: y) } }
            pts.append(BoardPoint(x: 6, y: 6))
            return pts
        case 9:
            let corners = [2, 6]
            var pts = corners.flatMap { y in corners.map { x in BoardPoint(x: x, y: y) } }
            pts.append(BoardPoint(x: 4, y: 4))
            return pts
        default:
            return []
        }
    }

    // MARK: - 导航与分支控制

    public func jumpToTurn(_ turn: Int) {
        currentTurn = max(0, min(turn, moves.count))
    }

    public func stepBackward() {
        if currentTurn > 0 { currentTurn -= 1 }
    }

    public func stepForward() {
        if currentTurn < moves.count { currentTurn += 1 }
    }

    public func undoLastMove() {
        guard currentTurn > 0 else { return }
        if currentTurn < moves.count {
            moves.removeSubrange(currentTurn..<moves.count)
            snapshots.removeSubrange((currentTurn + 1)..<snapshots.count)
        }
        moves.removeLast()
        snapshots.removeLast()
        currentTurn = moves.count
    }

    // MARK: - 落子与规则校验

    /// 在当前局面执行一步动作（若当前处于历史手数，会自动截断后续分支以展开新变化）
    @discardableResult
    public func play(_ action: GoAction, forceColor: StoneColor? = nil) throws -> MoveRecord {
        let base = currentSnapshot
        let color = forceColor ?? base.nextPlayer

        switch action {
        case .pass:
            truncateFutureIfNeeded()
            let nextSnap = BoardSnapshot(
                grid: base.grid,
                nextPlayer: color.opposite,
                blackCaptures: base.blackCaptures,
                whiteCaptures: base.whiteCaptures,
                zobristHash: base.zobristHash,
                lastMove: .pass,
                consecutivePasses: base.consecutivePasses + 1
            )
            let record = MoveRecord(turnNumber: currentTurn + 1, color: color, action: .pass, capturedCount: 0)
            moves.append(record)
            snapshots.append(nextSnap)
            currentTurn = moves.count
            return record

        case .play(let pt):
            guard pt.x >= 0 && pt.x < size && pt.y >= 0 && pt.y < size else {
                throw MoveError.outOfBounds
            }
            let idx = pt.y * size + pt.x
            guard base.grid[idx] == .empty else {
                throw MoveError.occupied
            }

            var newGrid = base.grid
            var newHash = base.zobristHash
            newGrid[idx] = .stone(color)
            newHash ^= zobristValue(for: color, at: idx)

            // 1. 检查并提掉四个相邻方向上无气的对方棋块
            var captured = 0
            let opponent = color.opposite
            for nIdx in neighbors(of: idx) {
                if newGrid[nIdx] == .stone(opponent) {
                    let (group, liberties) = floodFillGroup(start: nIdx, color: opponent, in: newGrid)
                    if liberties == 0 {
                        for gIdx in group {
                            newGrid[gIdx] = .empty
                            newHash ^= zobristValue(for: opponent, at: gIdx)
                        }
                        captured += group.count
                    }
                }
            }

            // 2. 禁自杀检查：落子且提子后，己方所在棋块必须至少有 1 口气
            let (_, selfLiberties) = floodFillGroup(start: idx, color: color, in: newGrid)
            if selfLiberties == 0 {
                throw MoveError.suicide
            }

            // 3. 打劫与位置全局同形（Positional Superko）检查
            let historyHashes = Set(snapshots.prefix(currentTurn + 1).map { $0.zobristHash })
            if historyHashes.contains(newHash) {
                throw MoveError.koViolation
            }

            truncateFutureIfNeeded()
            let nextSnap = BoardSnapshot(
                grid: newGrid,
                nextPlayer: color.opposite,
                blackCaptures: base.blackCaptures + (color == .black ? captured : 0),
                whiteCaptures: base.whiteCaptures + (color == .white ? captured : 0),
                zobristHash: newHash,
                lastMove: .play(pt),
                consecutivePasses: 0
            )
            let record = MoveRecord(
                turnNumber: currentTurn + 1,
                color: color,
                action: .play(pt),
                capturedCount: captured
            )
            moves.append(record)
            snapshots.append(nextSnap)
            currentTurn = moves.count
            return record
        }
    }

    /// 检查某一点是否是合法着法（不修改棋盘状态）
    public func isLegalMove(at point: BoardPoint) -> Bool {
        let base = currentSnapshot
        let color = base.nextPlayer
        guard point.x >= 0 && point.x < size && point.y >= 0 && point.y < size else { return false }
        let idx = point.y * size + point.x
        guard base.grid[idx] == .empty else { return false }

        var newGrid = base.grid
        var newHash = base.zobristHash
        newGrid[idx] = .stone(color)
        newHash ^= zobristValue(for: color, at: idx)

        let opponent = color.opposite
        for nIdx in neighbors(of: idx) {
            if newGrid[nIdx] == .stone(opponent) {
                let (group, liberties) = floodFillGroup(start: nIdx, color: opponent, in: newGrid)
                if liberties == 0 {
                    for gIdx in group {
                        newGrid[gIdx] = .empty
                        newHash ^= zobristValue(for: opponent, at: gIdx)
                    }
                }
            }
        }
        let (_, selfLibs) = floodFillGroup(start: idx, color: color, in: newGrid)
        if selfLibs == 0 { return false }

        for i in 0...currentTurn {
            if snapshots[i].zobristHash == newHash {
                return false
            }
        }
        return true
    }

    // MARK: - 内部工具

    private func truncateFutureIfNeeded() {
        if currentTurn < moves.count {
            moves.removeSubrange(currentTurn..<moves.count)
            snapshots.removeSubrange((currentTurn + 1)..<snapshots.count)
        }
    }

    private func zobristValue(for color: StoneColor, at index: Int) -> UInt64 {
        color == .black ? zobristBlack[index] : zobristWhite[index]
    }

    private func neighbors(of index: Int) -> [Int] {
        let x = index % size
        let y = index / size
        var result: [Int] = []
        result.reserveCapacity(4)
        if x > 0 { result.append(index - 1) }
        if x + 1 < size { result.append(index + 1) }
        if y > 0 { result.append(index - size) }
        if y + 1 < size { result.append(index + size) }
        return result
    }

    /// BFS 获取同色相连棋块及其总气数
    private func floodFillGroup(start: Int, color: StoneColor, in grid: [IntersectionState]) -> ([Int], Int) {
        var visited = Set<Int>()
        var libertySet = Set<Int>()
        var queue = [start]
        visited.insert(start)

        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            for nIdx in neighbors(of: cur) {
                switch grid[nIdx] {
                case .empty:
                    libertySet.insert(nIdx)
                case .stone(let c) where c == color:
                    if !visited.contains(nIdx) {
                        visited.insert(nIdx)
                        queue.append(nIdx)
                    }
                default:
                    break
                }
            }
        }
        return (queue, libertySet.count)
    }
}
