import SwiftUI

/// SGF 棋谱导入 / 导出面板（支持直接粘贴微信/野狐/弈城棋谱，并一键进入 AI 全盘复盘）
struct SGFModalView: View {
    @ObservedObject var vm: GameViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var sgfText: String = ""
    @State private var errorText: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("粘贴 SGF 棋谱即可立即载入并开启 KataGo 职业级实时分析，或复制下方当前对局 SGF 分享保存。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                TextEditor(text: $sgfText)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.gray.opacity(0.25), lineWidth: 1)
                    )

                if let errorText {
                    Text(errorText)
                        .font(.caption)
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = sgfText
                        vm.showToast("已复制 SGF 棋谱到剪贴板")
                    } label: {
                        Label("复制 SGF", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        if let clip = UIPasteboard.general.string {
                            sgfText = clip
                        }
                    } label: {
                        Label("粘贴剪贴板", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    do {
                        try vm.importSGF(sgfText)
                        dismiss()
                    } catch {
                        errorText = error.localizedDescription
                    }
                } label: {
                    Label("导入此棋谱并进入 AI 复盘", systemImage: "arrow.down.doc.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
            }
            .padding()
            .navigationTitle("SGF 棋谱管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                sgfText = vm.exportCurrentSGF()
            }
        }
    }
}
