import Foundation

/// 解析后的 SGF 棋谱数据
public struct ParsedSGF {
    public let boardSize: Int
    public let komi: Double
    public let rules: GoRuleSet
    public let blackPlayer: String
    public let whitePlayer: String
    public let initialStones: [(StoneColor, BoardPoint)]
    public let moves: [(StoneColor, GoAction)]
}

/// 标准 SGF（Smart Game Format）棋谱编解码器
public enum SGFCodec {
    public enum SGFError: LocalizedError {
        case invalidFormat
        case unsupportedBoardSize(Int)

        public var errorDescription: String? {
            switch self {
            case .invalidFormat:
                return "无效的 SGF 棋谱格式，请确认包含 (;...)"
            case .unsupportedBoardSize(let sz):
                return "暂不支持 \(sz) 路棋盘，请使用 9 / 13 / 19 路棋谱"
            }
        }
    }

    /// 导出当前棋局为标准 SGF 文本
    public static func encode(
        boardSize: Int,
        komi: Double,
        rules: GoRuleSet,
        blackName: String = "黑方",
        whiteName: String = "KataGo 9D",
        initialStones: [(StoneColor, BoardPoint)],
        moves: [MoveRecord]
    ) -> String {
        var sgf = "(;GM[1]FF[4]CA[UTF-8]AP[KataWeiqi-iOS:1.0]"
        sgf += "SZ[\(boardSize)]"
        sgf += String(format: "KM[%.1f]", komi)
        sgf += "RU[\(rules.rawValue)]"
        sgf += "PB[\(escape(blackName))]PW[\(escape(whiteName))]"

        let initBlacks = initialStones.filter { $0.0 == .black }
        if !initBlacks.isEmpty {
            sgf += "AB" + initBlacks.map { "[\($0.1.toSGF())]" }.joined()
        }
        let initWhites = initialStones.filter { $0.0 == .white }
        if !initWhites.isEmpty {
            sgf += "AW" + initWhites.map { "[\($0.1.toSGF())]" }.joined()
        }

        for move in moves {
            let tag = move.color == .black ? "B" : "W"
            switch move.action {
            case .play(let pt):
                sgf += ";\(tag)[\(pt.toSGF())]"
            case .pass:
                sgf += ";\(tag)[]"
            }
        }
        sgf += ")"
        return sgf
    }

    /// 解析 SGF 文本的主线着法与棋盘元信息
    public static func decode(_ sgfString: String) throws -> ParsedSGF {
        let chars = Array(sgfString)
        guard let startIdx = chars.firstIndex(of: "(") else {
            throw SGFError.invalidFormat
        }

        var boardSize = 19
        var komi = 7.5
        var rules: GoRuleSet = .chinese
        var blackPlayer = "黑方"
        var whitePlayer = "白方"
        var initialStones: [(StoneColor, BoardPoint)] = []
        var moves: [(StoneColor, GoAction)] = []

        var i = startIdx + 1
        var depth = 1
        var seenFirstSubBranchEnd = false

        while i < chars.count && depth > 0 {
            let ch = chars[i]
            if ch == "(" {
                depth += 1
                i += 1
                continue
            } else if ch == ")" {
                depth -= 1
                if depth == 1 {
                    // 主线第一个子分支结束，后续兄弟分支忽略
                    seenFirstSubBranchEnd = true
                }
                i += 1
                continue
            }

            if seenFirstSubBranchEnd && depth > 1 {
                i += 1
                continue
            }

            if ch == ";" {
                i += 1
                continue
            }

            // 读取属性标识符（大写字母）
            if ch.isLetter {
                var key = ""
                while i < chars.count && chars[i].isLetter {
                    key.append(chars[i])
                    i += 1
                }
                key = key.uppercased()

                // 读取一个或多个 [...] 值
                var values: [String] = []
                while i < chars.count {
                    while i < chars.count && chars[i].isWhitespace { i += 1 }
                    guard i < chars.count && chars[i] == "[" else { break }
                    i += 1 // 跳过 '['
                    var val = ""
                    while i < chars.count && chars[i] != "]" {
                        if chars[i] == "\\" && i + 1 < chars.count {
                            i += 1
                            val.append(chars[i])
                        } else {
                            val.append(chars[i])
                        }
                        i += 1
                    }
                    if i < chars.count && chars[i] == "]" {
                        i += 1
                    }
                    values.append(val)
                }

                guard !seenFirstSubBranchEnd else { continue }

                switch key {
                case "SZ":
                    if let first = values.first, let sz = Int(first.trimmingCharacters(in: .whitespaces)) {
                        guard [9, 13, 19].contains(sz) else {
                            throw SGFError.unsupportedBoardSize(sz)
                        }
                        boardSize = sz
                    }
                case "KM":
                    if let first = values.first, let k = Double(first.trimmingCharacters(in: .whitespaces)) {
                        komi = k
                    }
                case "RU":
                    if let first = values.first?.lowercased() {
                        if first.contains("japan") {
                            rules = .japanese
                        } else if first.contains("tromp") {
                            rules = .trompTaylor
                        } else {
                            rules = .chinese
                        }
                    }
                case "PB":
                    if let v = values.first, !v.isEmpty { blackPlayer = v }
                case "PW":
                    if let v = values.first, !v.isEmpty { whitePlayer = v }
                case "AB":
                    for v in values {
                        if let pt = BoardPoint.fromSGF(v, boardSize: boardSize) {
                            initialStones.append((.black, pt))
                        }
                    }
                case "AW":
                    for v in values {
                        if let pt = BoardPoint.fromSGF(v, boardSize: boardSize) {
                            initialStones.append((.white, pt))
                        }
                    }
                case "B":
                    if let v = values.first {
                        let trimmed = v.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty || (boardSize == 19 && trimmed.lowercased() == "tt") {
                            moves.append((.black, .pass))
                        } else if let pt = BoardPoint.fromSGF(trimmed, boardSize: boardSize) {
                            moves.append((.black, .play(pt)))
                        }
                    }
                case "W":
                    if let v = values.first {
                        let trimmed = v.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty || (boardSize == 19 && trimmed.lowercased() == "tt") {
                            moves.append((.white, .pass))
                        } else if let pt = BoardPoint.fromSGF(trimmed, boardSize: boardSize) {
                            moves.append((.white, .play(pt)))
                        }
                    }
                default:
                    break
                }
            } else {
                i += 1
            }
        }

        return ParsedSGF(
            boardSize: boardSize,
            komi: komi,
            rules: rules,
            blackPlayer: blackPlayer,
            whitePlayer: whitePlayer,
            initialStones: initialStones,
            moves: moves
        )
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "]", with: "\\]")
    }
}
