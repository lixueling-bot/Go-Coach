import Foundation

/// 引擎当前运行状态
public enum EngineRuntimeState: Equatable {
    case idle
    case loading(String)
    case ready(modelName: String)
    case demoMode(reason: String)
    case error(String)

    public var isRealKataGo: Bool {
        if case .ready = self { return true }
        return false
    }

    public var badgeText: String {
        switch self {
        case .idle: return "引擎未启动"
        case .loading: return "加载 Metal 引擎…"
        case .ready(let name): return "KataGo Metal · \(name)"
        case .demoMode: return "演示模式（未链接 KataGo）"
        case .error(let msg): return "引擎错误：\(msg)"
        }
    }
}

/// KataGo Analysis Engine 异步流式服务层
/// 负责：模型查找（支持 Bundle 内置与 iPhone「文件」App 导入）、JSON 协议收发、请求取消与演示模式回退
@MainActor
public final class KataGoEngineService: ObservableObject {
    @Published public private(set) var state: EngineRuntimeState = .idle
    @Published public private(set) var activeModelName: String = "未加载"

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        return e
    }()
    private let decoder = JSONDecoder()

    private var activeQueryId: String?
    private var activeCallback: ((PositionAnalysis) -> Void)?
    private var demoTask: Task<Void, Never>?
    private var querySeq: Int = 0

    public init() {}

    // MARK: - 生命周期

    public func startEngine() {
        if case .ready = state { return }

        guard KataGoBridge.isEngineLinked else {
            state = .demoMode(reason: "尚未编译链接 KataGo 静态库，请先在 Mac 运行 scripts/setup_katago_ios.sh")
            return
        }

        guard let configURL = Bundle.main.url(forResource: "katago_ios", withExtension: "cfg") else {
            state = .error("缺少 katago_ios.cfg 配置文件")
            return
        }

        guard let modelURL = locateModelFile() else {
            state = .demoMode(reason: "未找到 .bin.gz 权重文件，请运行 scripts/download_model.sh 或通过「文件」App 导入")
            return
        }

        let displayModel = formatModelDisplayName(modelURL.lastPathComponent)
        activeModelName = displayModel
        state = .loading("正在初始化 \(displayModel)…")

        let started = KataGoBridge.shared().start(
            withModelPath: modelURL.path,
            configPath: configURL.path,
            onLine: { [weak self] jsonLine in
                Task { @MainActor [weak self] in
                    self?.handleResponseLine(jsonLine)
                }
            },
            onStatus: { [weak self] status, isError in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if isError {
                        self.state = .error(status)
                    } else if status.contains("已就绪") {
                        self.state = .ready(modelName: displayModel)
                    } else {
                        self.state = .loading(status)
                    }
                }
            }
        )

        if started {
            // 发送一次 query_version 握手确认引擎完成模型装载
            sendRawJSON(#"{"id":"handshake","action":"query_version"}"#)
        }
    }

    public func stopEngine() {
        demoTask?.cancel()
        activeQueryId = nil
        activeCallback = nil
        KataGoBridge.shared().stop()
        state = .idle
    }

    // MARK: - 分析查询

    /// 终止所有进行中的分析任务
    public func cancelCurrentAnalysis() {
        demoTask?.cancel()
        activeQueryId = nil
        activeCallback = nil

        guard state.isRealKataGo else { return }
        querySeq += 1
        let term = KataGoTerminateAllQuery(id: "term_\(querySeq)")
        if let data = try? encoder.encode(term), let line = String(data: data, encoding: .utf8) {
            KataGoBridge.shared().sendJSONLine(line)
        }
    }

    /// 发起单局面流式分析（支持搜索过程中每 150ms 推送实时胜率/选点/地盘热力图）
    public func analyzePosition(
        engine: GoBoardEngine,
        rules: GoRuleSet,
        komi: Double,
        maxVisits: Int,
        includeOwnership: Bool = true,
        onUpdate: @escaping (PositionAnalysis) -> Void
    ) {
        cancelCurrentAnalysis()

        querySeq += 1
        let qid = "q_\(querySeq)_t\(engine.currentTurn)"
        activeQueryId = qid
        activeCallback = onUpdate

        if state.isRealKataGo {
            let query = KataGoAnalysisQuery(
                id: qid,
                boardSize: engine.size,
                rules: rules,
                komi: komi,
                initialStones: engine.initialStones,
                moves: engine.movesUpToCurrentTurn(),
                maxVisits: maxVisits,
                analysisPVLen: 10,
                includeOwnership: includeOwnership,
                includePolicy: false,
                reportDuringSearchEvery: 0.15,
                firstReportDuringSearchAfter: 0.06
            )
            if let data = try? encoder.encode(query),
               let jsonLine = String(data: data, encoding: .utf8) {
                KataGoBridge.shared().sendJSONLine(jsonLine)
            }
        } else {
            // 演示模式回退：基于局部启发式生成合法 Top-3 选点与近似势力分布，便于无真机引擎时体验完整 UI
            let turn = engine.currentTurn
            let boardSize = engine.size
            let snapshot = engine.currentSnapshot
            let legalPoints = collectCandidateLegalPoints(engine: engine)
            demoTask = Task { [weak self] in
                let steps = [max(10, maxVisits / 4), max(20, maxVisits / 2), maxVisits]
                for (stepIdx, visits) in steps.enumerated() {
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    guard !Task.isCancelled, let self, self.activeQueryId == qid else { return }
                    let analysis = Self.buildDemoAnalysis(
                        turn: turn,
                        boardSize: boardSize,
                        snapshot: snapshot,
                        legalPoints: legalPoints,
                        visits: visits,
                        isDuringSearch: stepIdx < steps.count - 1,
                        includeOwnership: includeOwnership
                    )
                    self.activeCallback?(analysis)
                }
            }
        }
    }

    // MARK: - 内部解析

    private func sendRawJSON(_ line: String) {
        KataGoBridge.shared().sendJSONLine(line)
    }

    private func handleResponseLine(_ line: String) {
        guard let data = line.data(using: .utf8) else { return }

        // 握手响应检测
        if line.contains(#""id":"handshake""#) && line.contains(#""version""#) {
            state = .ready(modelName: activeModelName)
            return
        }

        guard let resp = try? decoder.decode(KataGoAnalysisResponse.self, from: data) else {
            return
        }

        if let err = resp.error {
            print("[KataGo Error] \(err)")
            return
        }

        guard resp.id == activeQueryId,
              resp.noResults != true,
              let root = resp.rootInfo else {
            return
        }

        let sortedMoves = (resp.moveInfos ?? []).sorted { $0.order < $1.order }
        let analysis = PositionAnalysis(
            turnNumber: resp.turnNumber ?? 0,
            isDuringSearch: resp.isDuringSearch ?? false,
            blackWinrate: clamp(root.winrate, 0.0, 1.0),
            blackScoreLead: root.scoreLead,
            totalVisits: root.visits,
            topMoves: sortedMoves,
            ownership: resp.ownership
        )

        activeCallback?(analysis)
    }

    // MARK: - 权重文件查找

    /// 查找顺序：1) iPhone「文件」App (Documents/) 中用户导入的最新 .bin.gz；2) App Bundle 内置权重
    private func locateModelFile() -> URL? {
        let fm = FileManager.default

        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first,
           let items = try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil) {
            if let userModel = items.first(where: { $0.lastPathComponent.hasSuffix(".bin.gz") }) {
                return userModel
            }
        }

        if let bundled = Bundle.main.url(forResource: "katago_model", withExtension: "bin.gz", subdirectory: "Models")
            ?? Bundle.main.url(forResource: "katago_model", withExtension: "bin.gz") {
            return bundled
        }

        if let resURL = Bundle.main.resourceURL,
           let enumerator = fm.enumerator(at: resURL, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                if fileURL.lastPathComponent.hasSuffix(".bin.gz") {
                    return fileURL
                }
            }
        }
        return nil
    }

    private func formatModelDisplayName(_ filename: String) -> String {
        if filename.contains("tf3") { return "TF3 超人网络" }
        if filename.contains("b28c512") { return "b28c512nbt" }
        if filename.contains("b18c384") { return "b18c384nbt" }
        if filename.contains("b10c128") { return "b10c128" }
        return filename.replacingOccurrences(of: ".bin.gz", with: "")
    }

    private func clamp(_ value: Double, _ lo: Double, _ hi: Double) -> Double {
        min(max(value, lo), hi)
    }

    // MARK: - 演示模式本地启发式分析（仅未链接 KataGo 静态库时启用）

    private func collectCandidateLegalPoints(engine: GoBoardEngine) -> [BoardPoint] {
        var scored: [(BoardPoint, Double)] = []
        let sz = engine.size
        let stars = Set(engine.starPoints)

        for y in 0..<sz {
            for x in 0..<sz {
                let pt = BoardPoint(x: x, y: y)
                guard engine.isLegalMove(at: pt) else { continue }

                var score = 0.0
                if stars.contains(pt) { score += 3.5 }
                // 三四线优先
                let dxEdge = min(x, sz - 1 - x)
                let dyEdge = min(y, sz - 1 - y)
                if (dxEdge == 2 || dxEdge == 3) && (dyEdge == 2 || dyEdge == 3) {
                    score += 3.0
                } else if dxEdge == 2 || dxEdge == 3 || dyEdge == 2 || dyEdge == 3 {
                    score += 1.6
                }

                // 靠近现有棋子（局部交锋优先）
                for oy in max(0, y - 2)...min(sz - 1, y + 2) {
                    for ox in max(0, x - 2)...min(sz - 1, x + 2) {
                        if engine.stone(at: BoardPoint(x: ox, y: oy)) != nil {
                            let dist = abs(ox - x) + abs(oy - y)
                            score += (dist == 1) ? 2.6 : 1.4
                        }
                    }
                }
                // 确定性微小扰动避免完全相同排序
                let jitter = Double(((x * 31 + y * 17 + engine.currentTurn * 13) % 100)) / 500.0
                scored.append((pt, score + jitter))
            }
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(8).map { $0.0 }
    }

    private static func buildDemoAnalysis(
        turn: Int,
        boardSize: Int,
        snapshot: GoBoardEngine.BoardSnapshot,
        legalPoints: [BoardPoint],
        visits: Int,
        isDuringSearch: Bool,
        includeOwnership: Bool
    ) -> PositionAnalysis {
        // 用简单势力扩散估算近似地盘归属（仅演示 UI 效果）
        var ownership: [Double]? = nil
        var balance = 0.0
        if includeOwnership {
            var map = [Double](repeating: 0.0, count: boardSize * boardSize)
            var stones: [(Int, Int, Double)] = []
            for y in 0..<boardSize {
                for x in 0..<boardSize {
                    if let c = snapshot.grid[y * boardSize + x].color {
                        stones.append((x, y, c == .black ? 1.0 : -1.0))
                    }
                }
            }
            for y in 0..<boardSize {
                for x in 0..<boardSize {
                    var inf = 0.0
                    for (sx, sy, sign) in stones {
                        let d2 = Double((x - sx) * (x - sx) + (y - sy) * (y - sy))
                        inf += sign / (1.0 + d2 * 0.45)
                    }
                    let clamped = tanh(inf * 0.85)
                    map[y * boardSize + x] = clamped
                    balance += clamped
                }
            }
            ownership = map
        }

        let scoreLead = (balance * 0.35) + Double(snapshot.blackCaptures - snapshot.whiteCaptures) - 1.2
        let winrate = 1.0 / (1.0 + exp(-scoreLead * 0.14))

        let topMoves: [KataGoMoveInfo] = legalPoints.prefix(5).enumerated().map { idx, pt in
            let delta = Double(idx) * (snapshot.nextPlayer == .black ? -0.4 : 0.4)
            let mScore = scoreLead + delta
            let mWin = 1.0 / (1.0 + exp(-mScore * 0.14))
            let mVisits = max(1, Int(Double(visits) * [0.46, 0.25, 0.15, 0.09, 0.05][idx]))
            var pv = [pt.toGTP(boardSize: boardSize)]
            if idx + 1 < legalPoints.count {
                pv.append(legalPoints[idx + 1].toGTP(boardSize: boardSize))
            }
            if idx + 2 < legalPoints.count {
                pv.append(legalPoints[idx + 2].toGTP(boardSize: boardSize))
            }
            return KataGoMoveInfo(
                move: pt.toGTP(boardSize: boardSize),
                visits: mVisits,
                winrate: mWin,
                scoreLead: mScore,
                prior: max(0.05, 0.32 - Double(idx) * 0.05),
                order: idx,
                pv: pv
            )
        }

        return PositionAnalysis(
            turnNumber: turn,
            isDuringSearch: isDuringSearch,
            blackWinrate: winrate,
            blackScoreLead: scoreLead,
            totalVisits: visits,
            topMoves: topMoves,
            ownership: ownership
        )
    }
}
