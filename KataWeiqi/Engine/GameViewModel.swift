import Combine
import Foundation
import SwiftUI

/// 主应用 ViewModel：统一调度棋盘状态、人机对弈、实时 AI 分析、胜率走势曲线、热力图与 SGF 导入导出
@MainActor
public final class GameViewModel: ObservableObject {
    // MARK: - 核心依赖
    public let engineService = KataGoEngineService()
    @Published public private(set) var board: GoBoardEngine

    // MARK: - 对局与分析设置
    @Published public var boardSize: Int = 19
    @Published public var ruleSet: GoRuleSet = .chinese
    @Published public var komi: Double = 7.5
    @Published public var appMode: AppMode = .playVsAI
    @Published public var humanColor: StoneColor = .black
    @Published public var aiStrength: AIStrengthPreset = .pro9D

    // MARK: - 可视化叠加开关
    @Published public var liveAnalysisEnabled: Bool = true
    @Published public var showTop3Hints: Bool = true
    @Published public var showOwnershipHeatmap: Bool = false
    @Published public var showCoordinates: Bool = true
    @Published public var showMoveNumbers: Bool = false
    @Published public var confirmBeforePlace: Bool = true

    // MARK: - 运行时 UI 状态
    @Published public private(set) var isAIThinking: Bool = false
    @Published public private(set) var currentAnalysis: PositionAnalysis?
    @Published public private(set) var analysisHistory: [Int: PositionAnalysis] = [:]
    @Published public private(set) var winrateCurve: [WinratePoint] = []
    @Published public var previewCandidateMove: String? = nil
    @Published public var pendingConfirmAction: GoAction? = nil
    @Published public var toastMessage: String? = nil
    @Published public var isBatchReviewing: Bool = false
    @Published public var batchReviewProgress: Double = 0.0

    /// 用于触发 SwiftUI 刷新棋盘视图的版本号
    @Published public private(set) var boardVersion: Int = 0

    private var toastDismissTask: Task<Void, Never>?
    private var batchReviewTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private var isAppActive: Bool = true
    private var resumeAIMoveOnForeground: Bool = false

    public init() {
        self.board = GoBoardEngine(size: 19)

        engineService.$state
            .sink { [weak self] newState in
                guard let self else { return }
                self.objectWillChange.send()
                if case .ready = newState, self.isAppActive {
                    self.triggerAnalysisIfNeeded()
                }
            }
            .store(in: &cancellables)

        engineService.startEngine()
        triggerAnalysisIfNeeded()
    }

    /// iOS 前后台生命周期保护：切后台时立即终止 Metal GPU 计算，避免被系统以 Background GPU 违规终止
    public func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .active:
            let wasInactive = !isAppActive
            isAppActive = true
            if wasInactive {
                if resumeAIMoveOnForeground {
                    resumeAIMoveOnForeground = false
                    requestAIMove()
                } else {
                    triggerAnalysisIfNeeded()
                }
            }
        case .inactive, .background:
            isAppActive = false
            if isAIThinking {
                resumeAIMoveOnForeground = true
                isAIThinking = false
            }
            stopBatchReview()
            engineService.cancelCurrentAnalysis()
        @unknown default:
            break
        }
    }

    // MARK: - 便捷属性

    public var currentTurn: Int { board.currentTurn }
    public var totalMoves: Int { board.totalMoves }
    public var nextPlayer: StoneColor { board.nextPlayer }
    public var isHumanTurn: Bool {
        appMode == .reviewAnalysis || board.nextPlayer == humanColor
    }

    public var pendingConfirmPoint: BoardPoint? {
        if case .play(let pt) = pendingConfirmAction { return pt }
        return nil
    }

    public var previewCandidateIndex: Int? {
        guard let target = previewCandidateMove?.uppercased(),
              let moves = currentAnalysis?.topMoves else {
            return nil
        }
        return moves.firstIndex { $0.move.uppercased() == target }
    }

    public var pendingConfirmLabel: String? {
        guard let action = pendingConfirmAction else { return nil }
        switch action {
        case .pass:
            return "停一手"
        case .play(let pt):
            let coord = pt.toGTP(boardSize: board.size)
            if let moves = currentAnalysis?.topMoves.prefix(3),
               let idx = moves.firstIndex(where: { $0.move.uppercased() == coord.uppercased() }) {
                return "#\(idx + 1) \(coord)"
            }
            return coord
        }
    }

    public func isCandidateSelected(_ info: KataGoMoveInfo) -> Bool {
        let key = info.move.uppercased()
        if previewCandidateMove == key { return true }
        if let action = pendingConfirmAction,
           let candidateAction = GoAction.fromGTP(key, boardSize: board.size),
           action == candidateAction {
            return true
        }
        return false
    }

    /// 获取当前选中预览变化图（PV）的着法坐标序列
    public var previewedPVPoints: [(BoardPoint, StoneColor, Int)] {
        guard let idx = previewCandidateIndex,
              let analysis = currentAnalysis,
              idx >= 0 && idx < analysis.topMoves.count else {
            return []
        }
        let pvStrings = analysis.topMoves[idx].pv
        var result: [(BoardPoint, StoneColor, Int)] = []
        var color = board.nextPlayer
        for (step, moveStr) in pvStrings.prefix(8).enumerated() {
            if let pt = BoardPoint.fromGTP(moveStr, boardSize: board.size) {
                result.append((pt, color, step + 1))
            }
            color = color.opposite
        }
        return result
    }

    // MARK: - 开新局与模式切换

    public func startNewGame(
        size: Int,
        rules: GoRuleSet,
        komi: Double,
        mode: AppMode,
        humanColor: StoneColor,
        strength: AIStrengthPreset
    ) {
        stopBatchReview()
        engineService.cancelCurrentAnalysis()

        self.boardSize = size
        self.ruleSet = rules
        self.komi = komi
        self.appMode = mode
        self.humanColor = humanColor
        self.aiStrength = strength

        self.board = GoBoardEngine(size: size)
        self.currentAnalysis = nil
        self.analysisHistory = [:]
        self.winrateCurve = []
        self.previewCandidateMove = nil
        self.pendingConfirmAction = nil
        self.isAIThinking = false
        self.boardVersion += 1

        if mode == .playVsAI && humanColor == .white {
            requestAIMove()
        } else {
            triggerAnalysisIfNeeded()
        }
    }

    public func switchMode(to newMode: AppMode) {
        guard appMode != newMode else { return }
        stopBatchReview()
        appMode = newMode
        previewCandidateMove = nil
        pendingConfirmAction = nil

        if newMode == .reviewAnalysis {
            liveAnalysisEnabled = true
            triggerAnalysisIfNeeded()
        } else if board.nextPlayer != humanColor {
            requestAIMove()
        } else {
            triggerAnalysisIfNeeded()
        }
    }

    // MARK: - 玩家交互落子

    /// 用户点击棋盘交叉点
    public func handleBoardTap(at point: BoardPoint) {
        guard !isBatchReviewing else { return }
        guard !isAIThinking else {
            showToast("AI 正在深度思考中…")
            return
        }
        guard isHumanTurn else { return }

        // 点击空白处：若开启防误触确认，第一次点击预览落点，第二次点击同一处确认落子
        if confirmBeforePlace {
            if pendingConfirmPoint == point {
                pendingConfirmAction = nil
                previewCandidateMove = nil
                commitHumanMove(.play(point))
            } else {
                guard board.isLegalMove(at: point) else {
                    showToast("此处不可落子")
                    return
                }
                pendingConfirmAction = .play(point)
                if let previewKey = previewCandidateMove,
                   BoardPoint.fromGTP(previewKey, boardSize: board.size) != point {
                    previewCandidateMove = nil
                }
            }
        } else {
            commitHumanMove(.play(point))
        }
    }

    /// 点击确认按钮落下预览棋子（支持棋盘点选与高概率推荐步直接确认）
    public func confirmPendingMove() {
        guard let action = pendingConfirmAction else { return }
        pendingConfirmAction = nil
        previewCandidateMove = nil
        commitHumanMove(action)
    }

    public func cancelPendingMove() {
        pendingConfirmAction = nil
        previewCandidateMove = nil
    }

    /// 停一手（Pass）
    public func playPass() {
        guard !isAIThinking, isHumanTurn else { return }
        pendingConfirmAction = nil
        previewCandidateMove = nil
        commitHumanMove(.pass)
    }

    private func commitHumanMove(_ action: GoAction) {
        do {
            let record = try board.play(action)
            previewCandidateMove = nil
            pendingConfirmAction = nil
            boardVersion += 1

            if case .play = action {
                StoneSoundPlayer.shared.playStonePlace(isCapture: record.capturedCount > 0)
            } else {
                showToast("\(record.color.chineseName)停一手")
            }

            // 若截断了旧分支，清理后续过期分析缓存
            pruneAnalysisHistory(after: board.currentTurn)

            if board.isGameOverByPasses {
                showToast("双方连续停一手，终局进入 AI 形势判定")
                liveAnalysisEnabled = true
                showOwnershipHeatmap = true
                triggerAnalysisIfNeeded()
                return
            }

            if appMode == .playVsAI && board.nextPlayer != humanColor {
                requestAIMove()
            } else {
                triggerAnalysisIfNeeded()
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    // MARK: - AI 落子与实时复盘分析

    /// 让 KataGo 计算并落子（人机对弈模式）
    public func requestAIMove() {
        guard !isBatchReviewing else { return }
        isAIThinking = true
        previewCandidateMove = nil
        pendingConfirmAction = nil
        let targetTurn = board.currentTurn

        engineService.analyzePosition(
            engine: board,
            rules: ruleSet,
            komi: komi,
            maxVisits: aiStrength.playVisits,
            includeOwnership: true
        ) { [weak self] analysis in
            guard let self, self.board.currentTurn == targetTurn else { return }
            self.recordAnalysis(analysis, forTurn: targetTurn)

            // 等待搜索完成（isDuringSearch == false）后落子
            guard !analysis.isDuringSearch else { return }
            self.isAIThinking = false

            guard let bestMove = analysis.topMoves.first,
                  let action = GoAction.fromGTP(bestMove.move, boardSize: self.board.size) else {
                self.showToast("AI 停一手")
                _ = try? self.board.play(.pass)
                self.boardVersion += 1
                return
            }

            do {
                let rec = try self.board.play(action)
                self.boardVersion += 1
                if case .play = action {
                    StoneSoundPlayer.shared.playStonePlace(isCapture: rec.capturedCount > 0)
                } else {
                    self.showToast("AI 停一手")
                }

                // 落子后自动开启当前轮到玩家局面的实时分析
                if self.liveAnalysisEnabled {
                    self.triggerAnalysisIfNeeded()
                }
            } catch {
                self.showToast("AI 落子异常：\(error.localizedDescription)")
            }
        }
    }

    /// 触发当前局面的实时分析（胜率条、目差、前3选点、地盘热力图）
    public func triggerAnalysisIfNeeded() {
        guard liveAnalysisEnabled || showOwnershipHeatmap || showTop3Hints else {
            engineService.cancelCurrentAnalysis()
            return
        }
        guard !isAIThinking else { return }

        let targetTurn = board.currentTurn
        let visits = (appMode == .reviewAnalysis) ? max(aiStrength.playVisits, 400) : min(aiStrength.playVisits, 400)

        engineService.analyzePosition(
            engine: board,
            rules: ruleSet,
            komi: komi,
            maxVisits: visits,
            includeOwnership: true
        ) { [weak self] analysis in
            guard let self, self.board.currentTurn == targetTurn else { return }
            self.recordAnalysis(analysis, forTurn: targetTurn)
        }
    }

    public func toggleLiveAnalysis() {
        liveAnalysisEnabled.toggle()
        if liveAnalysisEnabled {
            triggerAnalysisIfNeeded()
        } else {
            engineService.cancelCurrentAnalysis()
        }
    }

    /// 点击高概率候选选点卡片：预览其主变变化图，并直接联动底部「确认落子」按钮（无需再回棋盘点选）
    public func toggleCandidatePreview(index: Int) {
        guard let analysis = currentAnalysis,
              index >= 0 && index < analysis.topMoves.count else {
            return
        }
        let info = analysis.topMoves[index]
        let moveKey = info.move.uppercased()

        if previewCandidateMove == moveKey {
            previewCandidateMove = nil
            pendingConfirmAction = nil
            return
        }

        previewCandidateMove = moveKey

        guard !isBatchReviewing && !isAIThinking && isHumanTurn,
              let action = GoAction.fromGTP(moveKey, boardSize: board.size) else {
            return
        }
        switch action {
        case .pass:
            pendingConfirmAction = .pass
        case .play(let pt):
            if board.isLegalMove(at: pt) {
                pendingConfirmAction = .play(pt)
            }
        }
    }

    /// 直接采用当前第 index 个 AI 推荐选点落子
    public func playRecommendedMove(index: Int) {
        guard !isAIThinking,
              let analysis = currentAnalysis,
              index >= 0 && index < analysis.topMoves.count,
              let action = GoAction.fromGTP(analysis.topMoves[index].move, boardSize: board.size) else {
            return
        }
        pendingConfirmAction = nil
        previewCandidateMove = nil
        commitHumanMove(action)
    }

    // MARK: - 悔棋与历史手数导航

    public func undoMove() {
        stopBatchReview()
        engineService.cancelCurrentAnalysis()
        isAIThinking = false
        pendingConfirmAction = nil
        previewCandidateMove = nil

        if appMode == .playVsAI && board.currentTurn >= 2 && board.nextPlayer == humanColor {
            // 人机模式下连悔两手（撤回 AI 和自己各一手）
            board.undoLastMove()
            board.undoLastMove()
        } else {
            board.undoLastMove()
        }
        pruneAnalysisHistory(after: board.currentTurn)
        currentAnalysis = analysisHistory[board.currentTurn]
        boardVersion += 1
        triggerAnalysisIfNeeded()
    }

    public func jumpToTurn(_ turn: Int) {
        guard !isBatchReviewing else { return }
        engineService.cancelCurrentAnalysis()
        isAIThinking = false
        pendingConfirmAction = nil
        previewCandidateMove = nil

        board.jumpToTurn(turn)
        currentAnalysis = analysisHistory[board.currentTurn]
        boardVersion += 1
        triggerAnalysisIfNeeded()
    }

    public func stepBackward() { jumpToTurn(board.currentTurn - 1) }
    public func stepForward() { jumpToTurn(board.currentTurn + 1) }
    public func jumpToStart() { jumpToTurn(0) }
    public func jumpToEnd() { jumpToTurn(board.totalMoves) }

    // MARK: - 全盘一键复盘（构建完整胜率走势曲线）

    public func startFullGameReview() {
        guard board.totalMoves > 0 else {
            showToast("当前棋局尚未落子")
            return
        }
        stopBatchReview()
        appMode = .reviewAnalysis
        liveAnalysisEnabled = true
        isBatchReviewing = true
        batchReviewProgress = 0
        let total = board.totalMoves

        batchReviewTask = Task { [weak self] in
            guard let self else { return }
            for turn in 0...total {
                if Task.isCancelled { break }
                self.board.jumpToTurn(turn)
                self.boardVersion += 1

                await withCheckedContinuation { continuation in
                    var resumed = false
                    self.engineService.analyzePosition(
                        engine: self.board,
                        rules: self.ruleSet,
                        komi: self.komi,
                        maxVisits: 120,
                        includeOwnership: true
                    ) { analysis in
                        self.recordAnalysis(analysis, forTurn: turn)
                        if !analysis.isDuringSearch && !resumed {
                            resumed = true
                            continuation.resume()
                        }
                    }
                }
                self.batchReviewProgress = Double(turn + 1) / Double(total + 1)
            }
            self.isBatchReviewing = false
            self.showToast("全盘 AI 复盘完成！拖动下方胜率曲线可定位恶手")
        }
    }

    public func stopBatchReview() {
        batchReviewTask?.cancel()
        batchReviewTask = nil
        isBatchReviewing = false
    }

    // MARK: - SGF 导入导出

    public func exportCurrentSGF() -> String {
        let blackName = (appMode == .playVsAI && humanColor == .black) ? "人类棋手" : "KataGo 9D"
        let whiteName = (appMode == .playVsAI && humanColor == .white) ? "人类棋手" : "KataGo 9D"
        return SGFCodec.encode(
            boardSize: board.size,
            komi: komi,
            rules: ruleSet,
            blackName: blackName,
            whiteName: whiteName,
            initialStones: board.initialStones,
            moves: board.moves
        )
    }

    public func importSGF(_ sgfText: String) throws {
        let parsed = try SGFCodec.decode(sgfText)
        stopBatchReview()
        engineService.cancelCurrentAnalysis()

        let newBoard = GoBoardEngine(size: parsed.boardSize, initialStones: parsed.initialStones)
        for (color, action) in parsed.moves {
            _ = try? newBoard.play(action, forceColor: color)
        }

        self.boardSize = parsed.boardSize
        self.ruleSet = parsed.rules
        self.komi = parsed.komi
        self.appMode = .reviewAnalysis
        self.board = newBoard
        self.analysisHistory = [:]
        self.winrateCurve = []
        self.currentAnalysis = nil
        self.previewCandidateMove = nil
        self.pendingConfirmAction = nil
        self.liveAnalysisEnabled = true
        self.boardVersion += 1

        showToast("已导入 \(parsed.boardSize) 路棋谱（共 \(newBoard.totalMoves) 手）")
        triggerAnalysisIfNeeded()
    }

    // MARK: - 胜率历史管理

    private func recordAnalysis(_ analysis: PositionAnalysis, forTurn turn: Int) {
        currentAnalysis = analysis
        analysisHistory[turn] = analysis
        rebuildWinrateCurve()
    }

    private func pruneAnalysisHistory(after turn: Int) {
        analysisHistory = analysisHistory.filter { $0.key <= turn }
        rebuildWinrateCurve()
    }

    private func rebuildWinrateCurve() {
        let sortedTurns = analysisHistory.keys.sorted()
        var points: [WinratePoint] = []
        var prevBlackWin: Double? = nil

        for t in sortedTurns {
            guard let item = analysisHistory[t] else { continue }
            var drop = 0.0
            if let prev = prevBlackWin, t > 0, t <= board.moves.count {
                let mover = board.moves[t - 1].color
                // 若黑方刚下完，黑胜率大幅下跌则说明黑棋出现恶手
                if mover == .black {
                    drop = max(0.0, prev - item.blackWinrate)
                } else {
                    drop = max(0.0, item.blackWinrate - prev)
                }
            }
            points.append(WinratePoint(
                turnNumber: t,
                blackWinrate: item.blackWinrate,
                blackScoreLead: item.blackScoreLead,
                winrateDrop: drop
            ))
            prevBlackWin = item.blackWinrate
        }
        winrateCurve = points
    }

    public func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
