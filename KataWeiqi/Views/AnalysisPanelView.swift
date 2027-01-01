import SwiftUI

/// 实时 AI 复盘分析面板：
/// 包含 黑/白动态胜率条、目差预测、搜索节点数、以及可点击预览变化图（PV）的前 3 推荐选点卡片
struct AnalysisPanelView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        VStack(spacing: 10) {
            // 1. 胜率条与目差总览
            winrateHeader

            // 2. 前 3 推荐选点卡片（点击预览变化图，右侧箭头直接采纳落子）
            top3CandidatesStrip
        }
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private var winrateHeader: some View {
        let blackWin = vm.currentAnalysis?.blackWinrate ?? 0.5
        let whiteWin = 1.0 - blackWin
        let scoreText = vm.currentAnalysis?.formattedScoreLead ?? "等待分析…"
        let visits = vm.currentAnalysis?.totalVisits ?? 0
        let searching = (vm.currentAnalysis?.isDuringSearch ?? false) || vm.isAIThinking

        return VStack(spacing: 7) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(Color.black)
                        .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                        .frame(width: 10, height: 10)
                    Text(String(format: "黑 %.1f%%", blackWin * 100))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    ProgressView()
                        .scaleEffect(0.62)
                        .tint(.cyan)
                        .frame(width: 12, height: 12)
                        .opacity(searching ? 1 : 0)
                    Text(scoreText)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(scoreColor)
                        .lineLimit(1)
                    if visits > 0 {
                        Text("· \(visits)v")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Color.black.opacity(0.35), in: Capsule())

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    Text(String(format: "白 %.1f%%", whiteWin * 100))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.9))
                        .lineLimit(1)
                    Circle().fill(Color.white)
                        .frame(width: 10, height: 10)
                }
            }
            .frame(height: 24)

            // 动态双色胜率分割条
            GeometryReader { geo in
                let blackWidth = max(4, min(geo.size.width - 4, geo.size.width * CGFloat(blackWin)))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.94), Color(white: 0.78)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )

                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.14, green: 0.16, blue: 0.22), Color(red: 0.05, green: 0.06, blue: 0.09)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: blackWidth)
                        .animation(.easeOut(duration: 0.22), value: blackWin)

                    // 50% 均势刻度线
                    Rectangle()
                        .fill(Color.orange.opacity(0.7))
                        .frame(width: 1.5)
                        .offset(x: geo.size.width / 2)
                }
            }
            .frame(height: 9)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.8)
            )
        }
    }

    private var scoreColor: Color {
        guard let lead = vm.currentAnalysis?.blackScoreLead else { return .white.opacity(0.75) }
        if abs(lead) < 0.5 { return .cyan }
        return lead > 0 ? Color(red: 0.45, green: 0.92, blue: 0.68) : Color(red: 0.98, green: 0.82, blue: 0.45)
    }

    private var top3CandidatesStrip: some View {
        let moves = Array((vm.currentAnalysis?.topMoves ?? []).prefix(3))
        let colors: [Color] = [
            Color(red: 0.12, green: 0.80, blue: 0.52),
            Color(red: 0.22, green: 0.65, blue: 0.98),
            Color(red: 0.96, green: 0.68, blue: 0.20)
        ]

        return HStack(spacing: 8) {
            if moves.isEmpty {
                Text(vm.liveAnalysisEnabled ? "正在计算前 3 高概率推荐选点…" : "已暂停实时 AI 分析")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            } else {
                ForEach(0..<3, id: \.self) { idx in
                    if idx < moves.count {
                        let info = moves[idx]
                        let isSelected = vm.isCandidateSelected(info)
                        let moverWin = (vm.nextPlayer == .black) ? info.winrate : (1.0 - info.winrate)
                        let moverLead = (vm.nextPlayer == .black) ? info.scoreLead : -info.scoreLead
                        let accent = colors[min(idx, colors.count - 1)]

                        Button {
                            vm.toggleCandidatePreview(index: idx)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Text("#\(idx + 1)")
                                        .font(.system(size: 10, weight: .black, design: .rounded))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(accent, in: Capsule())

                                    Text(info.move.uppercased())
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .lineLimit(1)

                                    Spacer(minLength: 0)

                                    if isSelected {
                                        Text(vm.pendingConfirmAction != nil ? "已选" : "变化")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(accent)
                                            .lineLimit(1)
                                    }
                                }

                                HStack {
                                    Text(String(format: "%.1f%%", moverWin * 100))
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.9))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(String(format: "%+.1f目", moverLead))
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.62))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                }
                            }
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(
                                isSelected ? accent.opacity(0.22) : Color.white.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(isSelected ? accent : Color.white.opacity(0.1), lineWidth: isSelected ? 1.5 : 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("选中并预览变化图") { vm.toggleCandidatePreview(index: idx) }
                            Button("直接落子 (\(info.move.uppercased()))") { vm.playRecommendedMove(index: idx) }
                        }
                    } else {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.white.opacity(0.02))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(Color.white.opacity(0.05), lineWidth: 0.8)
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(height: 48)
    }
}
