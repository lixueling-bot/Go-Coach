import Foundation

/// 棋子颜色
public enum StoneColor: Int, Codable, Hashable, CaseIterable {
    case black = 1
    case white = 2

    public var opposite: StoneColor {
        self == .black ? .white : .black
    }

    public var gtpString: String {
        self == .black ? "B" : "W"
    }

    public var chineseName: String {
        self == .black ? "黑棋" : "白棋"
    }
}

/// 棋盘交叉点状态
public enum IntersectionState: Equatable, Hashable {
    case empty
    case stone(StoneColor)

    public var color: StoneColor? {
        if case .stone(let c) = self { return c }
        return nil
    }
}

/// 棋盘坐标（x: 0..<size 从左到右, y: 0..<size 从上到下）
public struct BoardPoint: Hashable, Codable, CustomStringConvertible {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    /// 标准 GTP 横坐标字母表（按围棋惯例跳过字母 'I'）
    private static let gtpColumns: [Character] = Array("ABCDEFGHJKLMNOPQRST")

    public static func columnLabel(for x: Int) -> String {
        guard x >= 0 && x < gtpColumns.count else { return "?" }
        return String(gtpColumns[x])
    }

    /// 转为 KataGo / GTP 坐标字符串（如 "Q16"，y=0 为棋盘最顶行即 size）
    public func toGTP(boardSize: Int) -> String {
        guard x >= 0 && x < boardSize && y >= 0 && y < boardSize else {
            return "pass"
        }
        let col = Self.gtpColumns[x]
        let row = boardSize - y
        return "\(col)\(row)"
    }

    /// 从 KataGo / GTP 坐标字符串解析（如 "D4", "Q16"）
    public static func fromGTP(_ str: String, boardSize: Int) -> BoardPoint? {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if trimmed == "PASS" || trimmed.isEmpty { return nil }
        guard let first = trimmed.first,
              let x = gtpColumns.firstIndex(of: first),
              x < boardSize,
              let row = Int(trimmed.dropFirst()),
              row >= 1 && row <= boardSize else {
            return nil
        }
        let y = boardSize - row
        return BoardPoint(x: x, y: y)
    }

    /// 转为 SGF 坐标（如 "pd"）
    public func toSGF() -> String {
        guard x >= 0 && x < 26 && y >= 0 && y < 26 else { return "" }
        let cx = Character(UnicodeScalar(97 + x)!)
        let cy = Character(UnicodeScalar(97 + y)!)
        return "\(cx)\(cy)"
    }

    /// 从 SGF 坐标解析
    public static func fromSGF(_ str: String, boardSize: Int) -> BoardPoint? {
        let chars = Array(str.lowercased())
        guard chars.count == 2,
              let sx = chars[0].asciiValue,
              let sy = chars[1].asciiValue else {
            return nil
        }
        let x = Int(sx) - 97
        let y = Int(sy) - 97
        guard x >= 0 && x < boardSize && y >= 0 && y < boardSize else { return nil }
        return BoardPoint(x: x, y: y)
    }

    public var description: String { "(\(x),\(y))" }
}

/// 一步落子（正常落子或停一手）
public enum GoAction: Equatable, Hashable, Codable {
    case play(BoardPoint)
    case pass

    public func toGTP(boardSize: Int) -> String {
        switch self {
        case .play(let pt): return pt.toGTP(boardSize: boardSize)
        case .pass: return "pass"
        }
    }

    public static func fromGTP(_ str: String, boardSize: Int) -> GoAction? {
        let lower = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "pass" { return .pass }
        guard let pt = BoardPoint.fromGTP(str, boardSize: boardSize) else { return nil }
        return .play(pt)
    }
}

/// 历史手数记录
public struct MoveRecord: Identifiable, Equatable {
    public let id: Int
    public let turnNumber: Int // 1-indexed
    public let color: StoneColor
    public let action: GoAction
    public let capturedCount: Int

    public init(turnNumber: Int, color: StoneColor, action: GoAction, capturedCount: Int) {
        self.id = turnNumber
        self.turnNumber = turnNumber
        self.color = color
        self.action = action
        self.capturedCount = capturedCount
    }
}

/// 围棋规则配置
public enum GoRuleSet: String, CaseIterable, Identifiable, Codable {
    case chinese = "chinese"
    case japanese = "japanese"
    case trompTaylor = "tromp-taylor"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .chinese: return "中国规则（贴 7.5 目）"
        case .japanese: return "日本规则（贴 6.5 目）"
        case .trompTaylor: return "Tromp-Taylor"
        }
    }

    public var defaultKomi: Double {
        switch self {
        case .chinese, .trompTaylor: return 7.5
        case .japanese: return 6.5
        }
    }
}

/// 运行模式
public enum AppMode: String, CaseIterable, Identifiable {
    case playVsAI = "人机对弈"
    case reviewAnalysis = "复盘研究"

    public var id: String { rawValue }
}

/// AI 棋力 / 搜索节点档位（在 iPhone 18 Pro Metal + ANE 上）
public enum AIStrengthPreset: String, CaseIterable, Identifiable {
    case casual = "入门陪练"
    case amateur5D = "业余 5 段"
    case pro9D = "职业九段"
    case superhuman = "绝艺全力"

    public var id: String { rawValue }

    /// 每次落子 / 分析的目标访问节点数 (maxVisits)
    public var playVisits: Int {
        switch self {
        case .casual: return 24
        case .amateur5D: return 120
        case .pro9D: return 600
        case .superhuman: return 1600
        }
    }

    public var subtitle: String {
        switch self {
        case .casual: return "24 节点 · 瞬时响应"
        case .amateur5D: return "120 节点 · 约 0.4 秒"
        case .pro9D: return "600 节点 · 稳压职业九段"
        case .superhuman: return "1600 节点 · 深度计算"
        }
    }
}

/// 落子错误
public enum MoveError: LocalizedError, Equatable {
    case outOfBounds
    case occupied
    case suicide
    case koViolation

    public var errorDescription: String? {
        switch self {
        case .outOfBounds: return "落子位置超出棋盘范围"
        case .occupied: return "该交叉点已有棋子"
        case .suicide: return "禁着点：不能自杀"
        case .koViolation: return "打劫禁着：不能立即提回或重复全局局面"
        }
    }
}
