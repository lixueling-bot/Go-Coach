# Apple App Store Connect 上架资料包（直接复制粘贴）

本文件整理了在 [App Store Connect](https://appstoreconnect.apple.com) 创建并提交审核「弈九段（KataWeiqi）」所需的全部文案、隐私问卷答案与审核备注。

---

## 1. 应用基本信息

| 字段 | 建议填写内容（简体中文） | English (US) |
| :--- | :--- | :--- |
| **名称（Name）** | 弈九段 - 离线职业九段围棋 AI | KataWeiqi - Offline 9D Go AI |
| **副标题（Subtitle）** | 本地 Metal 加速 · 实时胜率与复盘 | Pro-Level Local Analysis & Play |
| **主类别（Primary Category）** | 游戏 → 桌面游戏（Games → Board） | Games → Board |
| **次类别（Secondary Category）** | 策略（Strategy） | Strategy |
| **年龄分级（Age Rating）** | **4+**（全部勾选「无」） | **4+** |
| **价格与销售范围** | 免费（或按需定价，全区/中国区） | Free |

---

## 2. 宣传文本与描述

### 宣传文本（Promotional Text，170 字内）
> 100% 本地离线运行，无需联网与会员费！在 iPhone 上直接体验超越职业九段的围棋 AI 对弈、实时胜率曲线、前 3 推荐选点、主变变化图与地盘热力图复盘。

### 应用描述（Description）
> 「弈九段」是一款专为围棋爱好者与进阶棋手打造的纯本地离线围棋对弈与职业级 AI 复盘软件。底层深度集成开源顶级引擎 KataGo，充分发挥 iPhone Apple Silicon 的 Metal GPU 与神经网络引擎算力，在断网环境下即可提供远超人类顶尖职业九段的对局与分析体验。
>
> 【核心功能】
> • 纯本地离线 9 段+ 棋力：内置预训练神经网络权重，无需云端服务器、无需订阅费，飞机/高铁上随时随地与职业九段级 AI 切磋。
> • 多档棋力自由调节：支持入门陪练、业余 5 段、职业九段到全力计算，兼顾 19 路、13 路与 9 路棋盘，支持中国规则（贴 7.5 目）与日本规则（贴 6.5 目）。
> • 实时职业级复盘分析：实时展示黑白胜率分割条、精确目差预测与前 3 推荐选点；轻点选点卡片即可在棋盘上投影后续 1–8 手主变变化图（PV）。
> • 地盘归属热力图：一键开启全盘地盘与死活归属可视化，形势判断一目了然。
> • 全场胜率走势图与恶手定位：支持「全盘一键复盘」，自动标红胜率骤降的恶手点，手指拖动曲线即可快速回看关键胜负处。
> • 专为手机 19 路设计的防误触落子：手指拖动十字准星瞄准 + 顶部坐标悬浮提示 + 二次确认，彻底告别大棋盘误点。
> • SGF 棋谱导入导出与权重热更新：支持粘贴标准 SGF 棋谱立刻分析，并支持通过 iPhone「文件」App 自由导入更新的 `.bin.gz` 开源权重文件。
>
> 【隐私与开源声明】
> 本应用不收集任何个人数据，不设账号系统，不含广告与第三方追踪 SDK。内置引擎基于 MIT 协议开源项目 KataGo，预训练权重遵循 KataGo Neural Network License。

### 关键词（Keywords，100 字符内）
```text
围棋,围棋AI,KataGo,复盘,棋谱,SGF,胜率分析,九段,离线围棋,人机对弈,Weiqi,Baduk
```

---

## 3. App 隐私（App Privacy）问卷标准答案

- **你或你的第三方合作伙伴是否从此 App 收集数据？** → 选择 **「否，我们不从此 App 收集数据」**。
- **隐私政策网址（Privacy Policy URL）**：将同目录下的 `PRIVACY_POLICY.md` 放到你的 GitHub 仓库或 GitHub Pages 链接即可填入。
- **出口合规证明（Export Compliance）**：已在 `Info.plist` 中配置 `ITSAppUsesNonExemptEncryption = false`，上传构建后无需每次手工填写。

---

## 4. App 审核信息（App Review Information）

- **是否需要登录？** → **取消勾选**（无需账号）。
- **审核备注（Review Notes，可直接粘贴）**：

```text
This app runs a 100% offline, on-device Go (Weiqi) board game and analysis engine powered by the open-source KataGo engine (MIT License) with official open-source neural network weights (KataGo Neural Network License).

How to test:
1. Launch the app: the 19x19 Go board opens immediately with live on-device AI analysis (winrate bar, score lead, and top-3 candidate moves).
2. Tap any intersection on the board (tap twice or tap "确认落子" to place a stone) to play against the AI.
3. Tap "地盘热图" to toggle the territory ownership heatmap, or tap any of the top-3 candidate cards (#1/#2/#3) to preview the AI's Principal Variation sequence on the board.
4. Tap the top-left engine status pill to view the in-app Privacy Promise and Open-Source License attributions.

No account, network connection, or special hardware is required.
```

---

## 5. 上架前最后检查清单

1. **付费 Apple Developer 账号**：需先加入 Apple Developer Program（\$99/年）。
2. **创建 App ID 与 App 记录**：在 App Store Connect 新建 App，Bundle ID 与 `release_appstore.sh` 中的 `APP_BUNDLE_ID` 保持一致。
3. **准备截图**：用 Xcode 模拟器（iPhone 16/18 Pro Max 6.9 英寸）或你的 iPhone 18 Pro 真机截 3~5 张图（对弈画面、前 3 选点+变化图画面、地盘热力图画面、全盘胜率曲线画面），拖入 App Store Connect。
4. **一键上传**：在 Mac 执行 `./scripts/setup_katago_ios.sh` 后，再执行 `./scripts/release_appstore.sh`（或 Xcode `Product → Archive → Distribute App → App Store Connect`）。
