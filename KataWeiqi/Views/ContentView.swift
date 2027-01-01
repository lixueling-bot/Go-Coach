import SwiftUI

/// 主工作台视图：深色棋院沉浸式界面，专为 iPhone 18 Pro 灵动岛与高刷屏布局优化
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm = GameViewModel()
    @State private var showNewGameSheet = false
    @State private var showSGFModal = false
    @State private var showAboutSheet = false

    var body: some View {
        ZStack {
            // 深邃曜石背景，凸显暖色榧木棋盘与热力图
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.08, blue: 0.11),
                    Color(red: 0.09, green: 0.11, blue: 0.15)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topHeaderBar
                AnalysisPanelView(vm: vm)
                GoBoardView(vm: vm)
                WinrateChartView(vm: vm)
                ControlBarView(
                    vm: vm,
                    onOpenNewGame: { showNewGameSheet = true },
                    onOpenSGF: { showSGFModal = true }
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            // 顶部浮动提示 Toast
            if let toast = vm.toastMessage {
                VStack {
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                        .shadow(radius: 10)
                        .padding(.top, 52)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.3), value: vm.toastMessage)
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, newPhase in
            vm.handleScenePhaseChange(newPhase)
        }
        .sheet(isPresented: $showNewGameSheet) {
            NewGameSheet(vm: vm)
        }
        .sheet(isPresented: $showSGFModal) {
            SGFModalView(vm: vm)
        }
        .sheet(isPresented: $showAboutSheet) {
            AboutView(vm: vm)
        }
    }

    private var topHeaderBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("弈九段")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)

                    // 引擎状态胶囊（点击查看关于与开源协议）
                    Button {
                        showAboutSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(vm.engineService.state.isRealKataGo ? Color.green : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(vm.engineService.state.badgeText)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.white.opacity(0.8))
                                .lineLimit(1)
                            Image(systemName: "info.circle")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.55))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // 提子与手数信息
                HStack(spacing: 10) {
                    Text("黑提 \(vm.board.currentSnapshot.blackCaptures)")
                    Text("白提 \(vm.board.currentSnapshot.whiteCaptures)")
                    Text("轮到\(vm.nextPlayer.chineseName)")
                        .foregroundColor(.cyan)
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white.opacity(0.62))
            }

            Spacer()

            // 人机对弈 / 复盘研究 一键切换
            Picker("模式", selection: Binding(
                get: { vm.appMode },
                set: { vm.switchMode(to: $0) }
            )) {
                Text("对弈").tag(AppMode.playVsAI)
                Text("复盘").tag(AppMode.reviewAnalysis)
            }
            .pickerStyle(.segmented)
            .frame(width: 112)
        }
        .frame(height: 44)
    }
}
