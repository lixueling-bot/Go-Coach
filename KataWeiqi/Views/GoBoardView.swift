import SwiftUI

/// 高精度 SwiftUI Canvas 围棋棋盘：
/// 支持 19/13/9 路榧木渲染、拖拽防误触十字瞄准、AI 前3推荐选点、主变变化图(PV)预览与地盘归属热力图
struct GoBoardView: View {
    @ObservedObject var vm: GameViewModel

    @State private var dragHoverPoint: BoardPoint? = nil

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let size = vm.board.size
            let margin: CGFloat = vm.showCoordinates ? max(18, side * 0.048) : max(10, side * 0.028)
            let gridSpan = side - margin * 2
            let cell = gridSpan / CGFloat(max(1, size - 1))

            ZStack(alignment: .top) {
                // 主棋盘 Canvas
                Canvas { context, canvasSize in
                    // 依赖 boardVersion 确保状态变化立即重绘
                    _ = vm.boardVersion

                    drawWoodBackground(context: &context, rect: CGRect(origin: .zero, size: canvasSize))
                    drawGridLines(context: &context, size: size, margin: margin, cell: cell)
                    drawStarPoints(context: &context, margin: margin, cell: cell)

                    if vm.showCoordinates {
                        drawCoordinates(context: &context, size: size, margin: margin, cell: cell)
                    }

                    // 1. 地盘归属热力图（在棋子下方/交错处柔和显示）
                    if vm.showOwnershipHeatmap, let ownership = vm.currentAnalysis?.ownership {
                        drawOwnershipHeatmap(
                            context: &context,
                            ownership: ownership,
                            size: size,
                            margin: margin,
                            cell: cell
                        )
                    }

                    // 2. 棋盘现有黑白棋子
                    drawStones(context: &context, size: size, margin: margin, cell: cell)

                    // 3. AI 前 3 推荐选点（仅在非预览变化图时显示）
                    if vm.showTop3Hints && vm.previewCandidateIndex == nil,
                       let analysis = vm.currentAnalysis {
                        drawTop3Hints(
                            context: &context,
                            topMoves: Array(analysis.topMoves.prefix(3)),
                            size: size,
                            margin: margin,
                            cell: cell
                        )
                    }

                    // 4. 点击某候选点后的主变变化图（PV 序列 1, 2, 3...）
                    let pvPoints = vm.previewedPVPoints
                    if !pvPoints.isEmpty {
                        drawPVSequence(context: &context, pvPoints: pvPoints, margin: margin, cell: cell)
                    }

                    // 5. 待确认落子点 / 手指拖拽防误触十字准星
                    if let activePt = dragHoverPoint ?? vm.pendingConfirmPoint {
                        let overlapsPVFirst = (dragHoverPoint == nil && pvPoints.first?.0 == activePt)
                        drawAimCrosshair(
                            context: &context,
                            point: activePt,
                            color: vm.nextPlayer,
                            size: size,
                            margin: margin,
                            cell: cell,
                            drawGhostStone: !overlapsPVFirst
                        )
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 6)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !vm.isAIThinking && vm.isHumanTurn else { return }
                            let pt = pointFromLocation(value.location, size: size, margin: margin, cell: cell)
                            if let pt, vm.board.stone(at: pt) == nil {
                                dragHoverPoint = pt
                            } else {
                                dragHoverPoint = nil
                            }
                        }
                        .onEnded { value in
                            let pt = dragHoverPoint ?? pointFromLocation(value.location, size: size, margin: margin, cell: cell)
                            dragHoverPoint = nil
                            if let pt {
                                vm.handleBoardTap(at: pt)
                            }
                        }
                )

                // 拖拽瞄准时顶部悬浮坐标提示（避免手指遮挡 19 路交叉点）
                if let hover = dragHoverPoint {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.nextPlayer == .black ? Color.black : Color.white)
                            .overlay(Circle().stroke(Color.gray.opacity(0.5), lineWidth: 1))
                            .frame(width: 12, height: 12)
                        Text("瞄准：\(hover.toGTP(boardSize: size))")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .offset(y: -38)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    // MARK: - 坐标映射

    private func pointFromLocation(_ loc: CGPoint, size: Int, margin: CGFloat, cell: CGFloat) -> BoardPoint? {
        let gx = Int(round((loc.x - margin) / cell))
        let gy = Int(round((loc.y - margin) / cell))
        guard gx >= 0 && gx < size && gy >= 0 && gy < size else { return nil }
        return BoardPoint(x: gx, y: gy)
    }

    // MARK: - Canvas 绘制模块

    private func drawWoodBackground(context: inout GraphicsContext, rect: CGRect) {
        let woodGrad = Gradient(colors: [
            Color(red: 0.89, green: 0.73, blue: 0.45),
            Color(red: 0.83, green: 0.65, blue: 0.36),
            Color(red: 0.78, green: 0.59, blue: 0.30)
        ])
        context.fill(
            Path(rect),
            with: .linearGradient(
                woodGrad,
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: rect.width, y: rect.height)
            )
        )

        // 细微木纹质感条纹
        var grainPath = Path()
        let step: CGFloat = max(8, rect.height / 36)
        var y: CGFloat = 0
        while y < rect.height {
            grainPath.move(to: CGPoint(x: 0, y: y))
            grainPath.addLine(to: CGPoint(x: rect.width, y: y + 1.5))
            y += step
        }
        context.stroke(grainPath, with: .color(Color(red: 0.48, green: 0.31, blue: 0.12).opacity(0.06)), lineWidth: 1.2)
    }

    private func drawGridLines(context: inout GraphicsContext, size: Int, margin: CGFloat, cell: CGFloat) {
        let lineColor = Color(red: 0.18, green: 0.12, blue: 0.06).opacity(0.82)
        var inner = Path()
        let endCoord = margin + CGFloat(size - 1) * cell

        for i in 0..<size {
            let offset = margin + CGFloat(i) * cell
            inner.move(to: CGPoint(x: margin, y: offset))
            inner.addLine(to: CGPoint(x: endCoord, y: offset))

            inner.move(to: CGPoint(x: offset, y: margin))
            inner.addLine(to: CGPoint(x: offset, y: endCoord))
        }
        context.stroke(inner, with: .color(lineColor), lineWidth: 0.85)

        // 外框略加粗
        let borderRect = CGRect(x: margin, y: margin, width: endCoord - margin, height: endCoord - margin)
        context.stroke(Path(borderRect), with: .color(lineColor), lineWidth: 1.5)
    }

    private func drawStarPoints(context: inout GraphicsContext, margin: CGFloat, cell: CGFloat) {
        let radius = max(2.2, cell * 0.14)
        let color = Color(red: 0.14, green: 0.09, blue: 0.04)
        for pt in vm.board.starPoints {
            let cx = margin + CGFloat(pt.x) * cell
            let cy = margin + CGFloat(pt.y) * cell
            let rect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(color))
        }
    }

    private func drawCoordinates(context: inout GraphicsContext, size: Int, margin: CGFloat, cell: CGFloat) {
        let fontSize = max(7.5, min(11, cell * 0.42))
        let textColor = Color(red: 0.25, green: 0.16, blue: 0.07).opacity(0.75)

        for i in 0..<size {
            let colLabel = BoardPoint.columnLabel(for: i)
            let rowLabel = "\(size - i)"
            let xPos = margin + CGFloat(i) * cell
            let yPos = margin + CGFloat(i) * cell

            let colText = Text(colLabel).font(.system(size: fontSize, weight: .semibold, design: .monospaced)).foregroundColor(textColor)
            context.draw(colText, at: CGPoint(x: xPos, y: margin * 0.44), anchor: .center)

            let rowText = Text(rowLabel).font(.system(size: fontSize, weight: .semibold, design: .monospaced)).foregroundColor(textColor)
            context.draw(rowText, at: CGPoint(x: margin * 0.44, y: yPos), anchor: .center)
        }
    }

    private func drawOwnershipHeatmap(
        context: inout GraphicsContext,
        ownership: [Double],
        size: Int,
        margin: CGFloat,
        cell: CGFloat
    ) {
        guard ownership.count == size * size else { return }
        let boxScale: CGFloat = 0.78

        for y in 0..<size {
            for x in 0..<size {
                let val = ownership[y * size + x] // +1 黑地, -1 白地
                let mag = abs(val)
                guard mag > 0.14 else { continue }

                let cx = margin + CGFloat(x) * cell
                let cy = margin + CGFloat(y) * cell
                let side = cell * boxScale * CGFloat(0.55 + 0.45 * min(1.0, mag))
                let rect = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
                let rounded = Path(roundedRect: rect, cornerRadius: max(2, side * 0.22))

                if val > 0 {
                    // 黑棋地盘：深墨青色热区
                    context.fill(rounded, with: .color(Color(red: 0.05, green: 0.12, blue: 0.20).opacity(min(0.62, mag * 0.62))))
                } else {
                    // 白棋地盘：暖象牙白高亮热区
                    context.fill(rounded, with: .color(Color(red: 0.98, green: 0.99, blue: 1.0).opacity(min(0.72, mag * 0.72))))
                }
            }
        }
    }

    private func drawStones(context: inout GraphicsContext, size: Int, margin: CGFloat, cell: CGFloat) {
        let snapshot = vm.board.currentSnapshot
        let radius = cell * 0.475

        // 构建最后手数映射（若开启手数显示）
        var turnLookup: [BoardPoint: Int] = [:]
        if vm.showMoveNumbers {
            for rec in vm.board.moves.prefix(vm.board.currentTurn) {
                if case .play(let pt) = rec.action {
                    turnLookup[pt] = rec.turnNumber
                }
            }
        }

        for y in 0..<size {
            for x in 0..<size {
                guard let color = snapshot.grid[y * size + x].color else { continue }
                let cx = margin + CGFloat(x) * cell
                let cy = margin + CGFloat(y) * cell
                drawSingleStone(context: &context, center: CGPoint(x: cx, y: cy), radius: radius, color: color, alpha: 1.0)

                if vm.showMoveNumbers, let num = turnLookup[BoardPoint(x: x, y: y)] {
                    let numText = Text("\(num)")
                        .font(.system(size: max(7, radius * 0.85), weight: .bold, design: .rounded))
                        .foregroundColor(color == .black ? .white.opacity(0.9) : .black.opacity(0.85))
                    context.draw(numText, at: CGPoint(x: cx, y: cy), anchor: .center)
                }
            }
        }

        // 最后一手圆环标记
        if case .play(let lastPt) = snapshot.lastMove {
            let cx = margin + CGFloat(lastPt.x) * cell
            let cy = margin + CGFloat(lastPt.y) * cell
            let stoneColor = snapshot.grid[lastPt.y * size + lastPt.x].color ?? .black
            let ringR = radius * 0.48
            let ringRect = CGRect(x: cx - ringR, y: cy - ringR, width: ringR * 2, height: ringR * 2)
            let markerColor: Color = (stoneColor == .black) ? Color(red: 0.98, green: 0.36, blue: 0.32) : Color(red: 0.85, green: 0.18, blue: 0.18)
            context.stroke(Path(ellipseIn: ringRect), with: .color(markerColor), lineWidth: max(1.6, cell * 0.09))
        }
    }

    private func drawSingleStone(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        color: StoneColor,
        alpha: Double
    ) {
        let shadowRect = CGRect(
            x: center.x - radius + 1.2,
            y: center.y - radius + 1.8,
            width: radius * 2,
            height: radius * 2
        )
        context.fill(Path(ellipseIn: shadowRect), with: .color(.black.opacity(0.28 * alpha)))

        let stoneRect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        let highlightCenter = CGPoint(x: center.x - radius * 0.32, y: center.y - radius * 0.32)

        if color == .black {
            let grad = Gradient(colors: [
                Color(white: 0.36).opacity(alpha),
                Color(white: 0.11).opacity(alpha),
                Color(white: 0.03).opacity(alpha)
            ])
            context.fill(
                Path(ellipseIn: stoneRect),
                with: .radialGradient(grad, center: highlightCenter, startRadius: 0, endRadius: radius * 1.35)
            )
        } else {
            let grad = Gradient(colors: [
                Color.white.opacity(alpha),
                Color(white: 0.93).opacity(alpha),
                Color(white: 0.78).opacity(alpha)
            ])
            context.fill(
                Path(ellipseIn: stoneRect),
                with: .radialGradient(grad, center: highlightCenter, startRadius: 0, endRadius: radius * 1.45)
            )
            context.stroke(Path(ellipseIn: stoneRect), with: .color(.black.opacity(0.18 * alpha)), lineWidth: 0.6)
        }
    }

    private func drawTop3Hints(
        context: inout GraphicsContext,
        topMoves: [KataGoMoveInfo],
        size: Int,
        margin: CGFloat,
        cell: CGFloat
    ) {
        let radius = cell * 0.45
        let palette: [Color] = [
            Color(red: 0.12, green: 0.80, blue: 0.52), // #1 翠绿最佳选点
            Color(red: 0.22, green: 0.65, blue: 0.98), // #2 天蓝次选
            Color(red: 0.96, green: 0.68, blue: 0.20)  // #3 琥珀三选
        ]

        for (idx, info) in topMoves.enumerated() {
            guard let pt = BoardPoint.fromGTP(info.move, boardSize: size) else { continue }
            let cx = margin + CGFloat(pt.x) * cell
            let cy = margin + CGFloat(pt.y) * cell
            let rect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
            let accent = palette[min(idx, palette.count - 1)]

            context.fill(Path(ellipseIn: rect), with: .color(accent.opacity(idx == 0 ? 0.88 : 0.74)))
            context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.9)), lineWidth: idx == 0 ? 1.8 : 1.1)

            // 中央显示当前落子方视角的胜率百分比
            let moverWinrate = (vm.nextPlayer == .black) ? info.winrate : (1.0 - info.winrate)
            let pctText = String(format: "%.0f", moverWinrate * 100.0)
            let label = Text(pctText)
                .font(.system(size: max(7, radius * 0.82), weight: .heavy, design: .rounded))
                .foregroundColor(.black.opacity(0.92))
            context.draw(label, at: CGPoint(x: cx, y: cy), anchor: .center)
        }
    }

    private func drawPVSequence(
        context: inout GraphicsContext,
        pvPoints: [(BoardPoint, StoneColor, Int)],
        margin: CGFloat,
        cell: CGFloat
    ) {
        let radius = cell * 0.45
        for (pt, color, stepNum) in pvPoints {
            let cx = margin + CGFloat(pt.x) * cell
            let cy = margin + CGFloat(pt.y) * cell
            drawSingleStone(context: &context, center: CGPoint(x: cx, y: cy), radius: radius, color: color, alpha: 0.82)

            let badge = Text("\(stepNum)")
                .font(.system(size: max(8, radius * 0.92), weight: .heavy, design: .rounded))
                .foregroundColor(color == .black ? Color(red: 0.35, green: 0.96, blue: 0.72) : Color(red: 0.08, green: 0.38, blue: 0.82))
            context.draw(badge, at: CGPoint(x: cx, y: cy), anchor: .center)
        }
    }

    private func drawAimCrosshair(
        context: inout GraphicsContext,
        point: BoardPoint,
        color: StoneColor,
        size: Int,
        margin: CGFloat,
        cell: CGFloat,
        drawGhostStone: Bool = true
    ) {
        let cx = margin + CGFloat(point.x) * cell
        let cy = margin + CGFloat(point.y) * cell
        let endCoord = margin + CGFloat(size - 1) * cell

        var cross = Path()
        cross.move(to: CGPoint(x: margin, y: cy))
        cross.addLine(to: CGPoint(x: endCoord, y: cy))
        cross.move(to: CGPoint(x: cx, y: margin))
        cross.addLine(to: CGPoint(x: cx, y: endCoord))
        context.stroke(cross, with: .color(Color.cyan.opacity(0.65)), lineWidth: 1.2)

        let r = cell * 0.47
        if drawGhostStone {
            drawSingleStone(context: &context, center: CGPoint(x: cx, y: cy), radius: r, color: color, alpha: 0.65)
        }
        let ringRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
        context.stroke(Path(ellipseIn: ringRect), with: .color(Color.cyan), lineWidth: drawGhostStone ? 2.0 : 2.6)
    }
}
