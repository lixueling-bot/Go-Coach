import SwiftUI

/// 底部控制与复盘工具栏
struct ControlBarView: View {
    @ObservedObject var vm: GameViewModel
    let onOpenNewGame: () -> Void
    let onOpenSGF: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            // 固定 40pt 高度的落子确认 / 状态栏，彻底杜绝弹出按钮导致棋盘上下晃动
            ZStack {
                if let pendingAction = vm.pendingConfirmAction, let pendingLabel = vm.pendingConfirmLabel {
                    HStack(spacing: 10) {
                        Button {
                            vm.cancelPendingMove()
                        } label: {
                            Label("取消", systemImage: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white.opacity(0.88))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            vm.confirmPendingMove()
                        } label: {
                            let title = (pendingAction == .pass) ? "确认停一手" : "确认落子 \(pendingLabel)"
                            Label(title, systemImage: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color(red: 0.25, green: 0.90, blue: 0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    HStack(spacing: 8) {
                        if vm.isAIThinking {
                            ProgressView()
                                .scaleEffect(0.75)
                                .tint(.cyan)
                            Text("AI 九段深度思考中…")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.cyan)
                        } else if vm.isBatchReviewing {
                            ProgressView()
                                .scaleEffect(0.75)
                                .tint(.orange)
                            Text("正在全盘 AI 复盘（\(Int(vm.batchReviewProgress * 100))%）…")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.orange)
                        } else {
                            Image(systemName: "hand.tap")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.5))
                            Text("点棋盘或上方 #1~#3 推荐选点，再点确认落子")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.55))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
                }
            }
            .frame(height: 40)

            // 第一行：可视化叠加快捷开关（选点、热力图、实时分析、手数）
            HStack(spacing: 8) {
                toggleChip(
                    title: "选点",
                    icon: "sparkles",
                    active: vm.showTop3Hints,
                    accent: Color(red: 0.16, green: 0.84, blue: 0.56)
                ) {
                    vm.showTop3Hints.toggle()
                    if vm.showTop3Hints { vm.triggerAnalysisIfNeeded() }
                }

                toggleChip(
                    title: "地盘热图",
                    icon: "square.grid.3x3.fill",
                    active: vm.showOwnershipHeatmap,
                    accent: .cyan
                ) {
                    vm.showOwnershipHeatmap.toggle()
                    if vm.showOwnershipHeatmap { vm.triggerAnalysisIfNeeded() }
                }

                toggleChip(
                    title: vm.liveAnalysisEnabled ? "分析中" : "暂停AI",
                    icon: vm.liveAnalysisEnabled ? "waveform.path.ecg" : "pause.fill",
                    active: vm.liveAnalysisEnabled,
                    accent: .orange
                ) {
                    vm.toggleLiveAnalysis()
                }

                toggleChip(
                    title: "手数",
                    icon: "number",
                    active: vm.showMoveNumbers,
                    accent: .purple
                ) {
                    vm.showMoveNumbers.toggle()
                }
            }
            .frame(height: 30)

            // 第二行：手数步进 + 悔棋 / 停一手 / SGF / 新局
            HStack(spacing: 6) {
                iconButton("backward.end.fill", disabled: vm.currentTurn == 0) { vm.jumpToStart() }
                iconButton("chevron.left", disabled: vm.currentTurn == 0) { vm.stepBackward() }
                iconButton("chevron.right", disabled: vm.currentTurn >= vm.totalMoves) { vm.stepForward() }
                iconButton("forward.end.fill", disabled: vm.currentTurn >= vm.totalMoves) { vm.jumpToEnd() }

                Divider()
                    .frame(height: 22)
                    .overlay(Color.white.opacity(0.15))

                compactActionButton("悔棋", icon: "arrow.uturn.backward", disabled: vm.currentTurn == 0) {
                    vm.undoMove()
                }
                compactActionButton("停手", icon: "hand.raised", disabled: vm.isAIThinking || !vm.isHumanTurn) {
                    vm.playPass()
                }
                compactActionButton("棋谱", icon: "doc.text") {
                    onOpenSGF()
                }
                compactActionButton("新局", icon: "plus.circle.fill", highlight: true) {
                    onOpenNewGame()
                }
            }
            .frame(height: 36)
        }
    }

    private func toggleChip(
        title: String,
        icon: String,
        active: Bool,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(active ? .black : .white.opacity(0.8))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                active ? accent : Color.white.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ systemName: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(disabled ? .white.opacity(0.25) : .white.opacity(0.9))
                .frame(width: 34, height: 36)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }

    private func compactActionButton(
        _ title: String,
        icon: String,
        disabled: Bool = false,
        highlight: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(
                disabled ? .white.opacity(0.25)
                : (highlight ? .black : .white.opacity(0.9))
            )
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                highlight ? Color.cyan : Color.white.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10)
            )
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }
}
