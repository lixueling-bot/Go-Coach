import SwiftUI

/// 关于页面：展示 App 隐私政策（100% 本地离线）、当前引擎权重状态与 KataGo 开源合规声明（满足 App Store 审核规范）
struct AboutView: View {
    @ObservedObject var vm: GameViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("应用与引擎状态") {
                    LabeledContent("版本", value: "1.0.0")
                    LabeledContent("运行引擎", value: vm.engineService.state.badgeText)
                    LabeledContent("推理后端", value: "Apple Metal GPU + CoreML ANE")
                    LabeledContent("离线状态", value: "100% 本地计算，无需联网")
                }

                Section("隐私承诺") {
                    Text("""
                    「弈九段」完全在你的 iPhone 本地运行，不注册账号、不收集任何个人身份信息、不接入第三方广告或统计追踪 SDK，你的对局与棋谱数据仅保存在本机设备中。
                    """)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                }

                Section("开源组件与权重许可声明") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("KataGo Engine (MIT License)")
                            .font(.subheadline.weight(.semibold))
                        Text("Copyright (c) David J. Wu (lightvector) and KataGo contributors. 本应用内置的围棋分析引擎基于开源项目 KataGo，遵循 MIT 开源协议。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("KataGo Neural Network Weights")
                            .font(.subheadline.weight(.semibold))
                        Text("本应用使用的预训练神经网络权重来自 KataGo Distributed Training (katagotraining.org)，遵循 KataGo Neural Network License 免费使用与分发条款。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                }

                Section("自定义更高棋力权重") {
                    Text("""
                    你可随时从 katagotraining.org 下载任意新的 .bin.gz 权重文件，通过 iPhone「文件」App 放入「我的 iPhone → 弈九段」目录后重启应用，即可自动加载最新模型。
                    """)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                }
            }
            .navigationTitle("关于与开源协议")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
