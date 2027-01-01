import Foundation

// MARK: - KataGo Analysis Engine JSON 请求

/// 发送给 KataGo `analysis` 引擎的单行 JSON 查询
public struct KataGoAnalysisQuery: Encodable {
    public let id: String
    public let boardXSize: Int
    public let boardYSize: Int
    public let rules: String
    public let komi: Double
    public let initialStones: [[String]]?
    public let moves: [[String]]
    public let maxVisits: Int
    public let analysisPVLen: Int
    public let includeOwnership: Bool
    public let includePolicy: Bool
    public let reportDuringSearchEvery: Double
    public let firstReportDuringSearchAfter: Double

    public init(
        id: String,
        boardSize: Int,
        rules: GoRuleSet,
        komi: Double,
        initialStones: [(StoneColor, BoardPoint)] = [],
        moves: [(StoneColor, GoAction)],
        maxVisits: Int,
        analysisPVLen: Int = 10,
        includeOwnership: Bool = true,
        includePolicy: Bool = false,
        reportDuringSearchEvery: Double = 0.15,
        firstReportDuringSearchAfter: Double = 0.06
    ) {
        self.id = id
        self.boardXSize = boardSize
        self.boardYSize = boardSize
        self.rules = rules.rawValue
        self.komi = komi
        self.initialStones = initialStones.isEmpty ? nil : initialStones.map {
            [$0.0.gtpString, $0.1.toGTP(boardSize: boardSize)]
        }
        self.moves = moves.map {
            [$0.0.gtpString, $0.1.toGTP(boardSize: boardSize)]
        }
        self.maxVisits = max(1, maxVisits)
        self.analysisPVLen = analysisPVLen
        self.includeOwnership = includeOwnership
        self.includePolicy = includePolicy
        self.reportDuringSearchEvery = reportDuringSearchEvery
        self.firstReportDuringSearchAfter = firstReportDuringSearchAfter
    }
}

/// 终止所有正在运行的分析任务
public struct KataGoTerminateAllQuery: Encodable {
    public let id: String
    public let action: String = "terminate_all"
}

// MARK: - KataGo Analysis Engine JSON 响应

/// KataGo 返回的单个候选选点信息
public struct KataGoMoveInfo: Decodable, Identifiable, Equatable {
    public var id: String { move }

    /// GTP 坐标（如 "Q16" 或 "pass"）
    public let move: String
    /// 搜索访问次数
    public let visits: Int
    /// 胜率（0.0 ~ 1.0，配置文件设为 BLACK 视角，即黑棋胜率）
    public let winrate: Double
    /// 目差预测（正值表示黑棋领先，负值表示白棋领先）
    public let scoreLead: Double
    /// 神经网络原始策略先验概率
    public let prior: Double
    /// 推荐排名（0 为最佳选点）
    public let order: Int
    /// 主变序列（Principal Variation，GTP 坐标数组）
    public let pv: [String]
}

/// 根节点全局评估信息
public struct KataGoRootInfo: Decodable, Equatable {
    public let winrate: Double
    public let scoreLead: Double
    public let visits: Int
    public let currentPlayer: String?
}

/// KataGo 单行 JSON 响应
public struct KataGoAnalysisResponse: Decodable, Equatable {
    public let id: String
    public let isDuringSearch: Bool?
    public let turnNumber: Int?
    public let noResults: Bool?
    public let rootInfo: KataGoRootInfo?
    public let moveInfos: [KataGoMoveInfo]?
    /// 长度为 boardSize * boardSize，按行优先（y=0..size-1, x=0..size-1），取值 -1(白) ~ +1(黑)
    public let ownership: [Double]?
    public let error: String?
}

// MARK: - UI 聚合分析快照

/// 某一手局面的完整 AI 分析结果
public struct PositionAnalysis: Equatable {
    public let turnNumber: Int
    public let isDuringSearch: Bool
    /// 黑棋胜率 (0.0 ~ 1.0)
    public let blackWinrate: Double
    /// 黑棋视角目差（>0 黑领先，<0 白领先）
    public let blackScoreLead: Double
    /// 总搜索节点数
    public let totalVisits: Int
    /// 排序后的候选选点（前 N 个）
    public let topMoves: [KataGoMoveInfo]
    /// 棋盘每个交叉点的归属预测（+1 黑，-1 白）
    public let ownership: [Double]?

    public var whiteWinrate: Double { 1.0 - blackWinrate }

    /// 格式化的领先描述，例如 "黑 +2.4 目" 或 "白 +1.1 目"
    public var formattedScoreLead: String {
        if abs(blackScoreLead) < 0.05 {
            return "均势 0.0 目"
        } else if blackScoreLead > 0 {
            return String(format: "黑 +%.1f 目", blackScoreLead)
        } else {
            return String(format: "白 +%.1f 目", abs(blackScoreLead))
        }
    }
}

/// 胜率曲线上的单个历史数据点
public struct WinratePoint: Identifiable, Equatable {
    public var id: Int { turnNumber }
    public let turnNumber: Int
    public let blackWinrate: Double
    public let blackScoreLead: Double
    /// 本手造成的胜率跌幅（相对上一手对当前落子方而言，>0 表示恶手损失）
    public let winrateDrop: Double
}
