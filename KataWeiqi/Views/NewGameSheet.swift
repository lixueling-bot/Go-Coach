import SwiftUI

/// 新开对局 / 引擎参数设置弹窗
struct NewGameSheet: View {
    @ObservedObject var vm: GameViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSize: Int
    @State private var selectedRule: GoRuleSet
    @State private var selectedKomi: Double
    @State private var selectedMode: AppMode
    @State private var selectedHumanColor: StoneColor
    @State private var selectedStrength: AIStrengthPreset

    init(vm: GameViewModel) {
        self.vm = vm
        _selectedSize = State(initialValue: vm.boardSize)
        _selectedRule = State(initialValue: vm.ruleSet)
        _selectedKomi = State(initialValue: vm.komi)
        _selectedMode = State(initialValue: vm.appMode)
        _selectedHumanColor = State(initialValue: vm.humanColor)
        _selectedStrength = State(initialValue: vm.aiStrength)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("模式选择") {
                    Picker("运行模式", selection: $selectedMode) {
                        ForEach(AppMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if selectedMode == .playVsAI {
                        Picker("你的执子颜色", selection: $selectedHumanColor) {
                            Text("执黑先行").tag(StoneColor.black)
                            Text("执白后行").tag(StoneColor.white)
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Section("棋盘与规则") {
                    Picker("棋盘路数", selection: $selectedSize) {
                        Text("19 路标准").tag(19)
                        Text("13 路中盘").tag(13)
                        Text("9 路快棋").tag(9)
                    }
                    .pickerStyle(.segmented)

                    Picker("规则体系", selection: $selectedRule) {
                        ForEach(GoRuleSet.allCases) { rule in
                            Text(rule.displayName).tag(rule)
                        }
                    }
                    .onChange(of: selectedRule) { _, newValue in
                        selectedKomi = newValue.defaultKomi
                    }

                    Stepper(value: $selectedKomi, in: 0...15, step: 0.5) {
                        HStack {
                            Text("贴目 (Komi)")
                            Spacer()
                            Text(String(format: "%.1f 目", selectedKomi))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                        }
                    }
                }

                Section("KataGo 棋力与思考深度") {
                    ForEach(AIStrengthPreset.allCases) { preset in
                        Button {
                            selectedStrength = preset
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.rawValue)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if selectedStrength == preset {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.cyan)
                                }
                            }
                        }
                    }
                }

                Section("操作手感") {
                    Toggle("防误触二次确认落子（19 路推荐）", isOn: $vm.confirmBeforePlace)
                    Toggle("显示棋盘边缘坐标 (A–T)", isOn: $vm.showCoordinates)
                }
            }
            .navigationTitle("新开对局与引擎设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始") {
                        vm.startNewGame(
                            size: selectedSize,
                            rules: selectedRule,
                            komi: selectedKomi,
                            mode: selectedMode,
                            humanColor: selectedHumanColor,
                            strength: selectedStrength
                        )
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}
