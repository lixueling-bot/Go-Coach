import SwiftUI

/// 全场交互式胜率走势曲线（支持手指拖动快速跳转到任意手数，自动标红胜率暴跌的恶手点）
struct WinrateChartView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("胜率走势（黑方视角）")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)
                Spacer()
                Text("第 \(vm.currentTurn) / \(vm.totalMoves) 手")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)

                if vm.isBatchReviewing {
                    Button("停止复盘") {
                        vm.stopBatchReview()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.orange)
                } else if vm.totalMoves > 0 {
                    Button("全盘复盘") {
                        vm.startFullGameReview()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.cyan)
                }
            }
            .frame(height: 18)

            GeometryReader { geo in
                let maxTurn = max(1, max(vm.totalMoves, vm.winrateCurve.last?.turnNumber ?? 1))

                Canvas { context, size in
                    // 50% 均势虚线
                    let midY = size.height * 0.5
                    var midPath = Path()
                    midPath.move(to: CGPoint(x: 0, y: midY))
                    midPath.addLine(to: CGPoint(x: size.width, y: midY))
                    context.stroke(
                        midPath,
                        with: .color(.white.opacity(0.18)),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                    )

                    guard !vm.winrateCurve.isEmpty else { return }

                    // 构建折线与填充面积
                    var linePath = Path()
                    var fillPath = Path()

                    for (idx, pt) in vm.winrateCurve.enumerated() {
                        let x = size.width * CGFloat(pt.turnNumber) / CGFloat(maxTurn)
                        let y = size.height * CGFloat(1.0 - pt.blackWinrate)
                        if idx == 0 {
                            linePath.move(to: CGPoint(x: x, y: y))
                            fillPath.move(to: CGPoint(x: x, y: size.height))
                            fillPath.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            linePath.addLine(to: CGPoint(x: x, y: y))
                            fillPath.addLine(to: CGPoint(x: x, y: y))
                        }
                    }

                    if let last = vm.winrateCurve.last {
                        let lastX = size.width * CGFloat(last.turnNumber) / CGFloat(maxTurn)
                        fillPath.addLine(to: CGPoint(x: lastX, y: size.height))
                        fillPath.closeSubpath()
                    }

                    context.fill(
                        fillPath,
                        with: .linearGradient(
                            Gradient(colors: [Color.cyan.opacity(0.28), Color.cyan.opacity(0.02)]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )
                    context.stroke(linePath, with: .color(Color.cyan), lineWidth: 2.0)

                    // 标红胜率跌幅 >= 8% 的恶手点
                    for pt in vm.winrateCurve where pt.winrateDrop >= 0.08 {
                        let x = size.width * CGFloat(pt.turnNumber) / CGFloat(maxTurn)
                        let y = size.height * CGFloat(1.0 - pt.blackWinrate)
                        let dotRect = CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)
                        context.fill(Path(ellipseIn: dotRect), with: .color(.red))
                    }

                    // 当前手数竖向游标
                    let curX = size.width * CGFloat(vm.currentTurn) / CGFloat(maxTurn)
                    var cursor = Path()
                    cursor.move(to: CGPoint(x: curX, y: 0))
                    cursor.addLine(to: CGPoint(x: curX, y: size.height))
                    context.stroke(cursor, with: .color(.yellow.opacity(0.85)), lineWidth: 1.5)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            guard vm.totalMoves > 0 else { return }
                            let ratio = min(max(0, val.location.x / max(1, geo.size.width)), 1)
                            let targetTurn = Int(round(ratio * CGFloat(vm.totalMoves)))
                            if targetTurn != vm.currentTurn {
                                vm.jumpToTurn(targetTurn)
                            }
                        }
                )
            }
            .frame(height: 58)
            .overlay(alignment: .top) {
                if vm.isBatchReviewing {
                    ProgressView(value: vm.batchReviewProgress)
                        .tint(.cyan)
                        .scaleEffect(x: 1, y: 0.6, anchor: .top)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}
