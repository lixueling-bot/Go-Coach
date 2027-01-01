# 弈九段（KataWeiqi iOS）— iPhone 18 Pro 本地职业九段围棋软件

一款专为 **iPhone 18 Pro** 打造的 **100% 离线本地原生围棋软件**，采用 **SwiftUI + 内嵌 KataGo（Metal GPU + CoreML/ANE 混合推理）** 架构。直接加载 KataGo 官方开源预训练权重，离线即可拥有远超人类顶尖职业九段的棋力与实时复盘分析能力。

---

## 核心特性

- **原汁原味职业九段+ AI（离线运行）**
  - 内嵌最新 KataGo Analysis Engine（Metal MPSGraph GPU + Apple Neural Engine 混合加速），专为 iPhone 18 Pro 调优线程与缓存内存（[`katago_ios.cfg`](KataWeiqi/Resources/katago_ios.cfg)）。
  - 支持直接放入官方 `.bin.gz` 权重（默认 `b18c384nbt`，约 70~98MB；也支持 `b28c512nbt` 或 2026 最新 `tf3` Transformer 网络）。
  - 开启了 iOS「文件」App 共享：日后无需重新编译，直接把新下载的 `.bin.gz` 拖进手机 `文件 -> 我的 iPhone -> 弈九段` 即可自动切换最新权重！
- **职业级实时 AI 复盘分析**
  - **动态胜率条 + 目差预测 + 实时节点数**：每 150ms 流式推送，对局和复盘时一目了然。
  - **前 3 推荐选点 & 主变变化图（PV）预览**：棋盘上用翠绿/天蓝/琥珀色标出前 3 候选点；点击下方选点卡片可在棋盘上直接投影 1~8 手后续变化图，长按可直接落子。
  - **地盘归属热力图（Ownership）**：一键开启/关闭全盘黑白势力与死活归属可视化。
  - **全场胜率走势曲线 + 恶手标红**：支持手指拖动快速跳转到任意手数，自动标红胜率暴跌（≥8%）的恶手点，支持「全盘一键复盘」。
- **专为 iPhone 19 路打造的棋盘体验**
  - SwiftUI Canvas 高精度榧木棋盘（支持 19 / 13 / 9 路）、中日规则、完整提子/禁自杀/Zobrist 全局同形打劫校验。
  - **防误触十字瞄准 + 悬浮坐标提示 + 二次确认**：手指拖动瞄准交叉点时顶部显示 `瞄准：Q16`，彻底解决手机 19 路误触问题。
  - 程序化合成真实木盘落子声（AVAudioEngine）+ 触感反馈，零外部音频资源依赖。
  - **SGF 棋谱导入导出**：支持粘贴野狐/弈城/微信棋谱直接进入 AI 复盘。

---

## 在 Mac 上一键编译安装到 iPhone 18 Pro

### 1. 安装前置工具（仅首次需要）
确保 Mac 已安装 **Xcode 16+**（从 App Store 安装并打开过一次），然后在终端执行：

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
brew install cmake ninja xcodegen
```

### 2. 一键编译 KataGo Metal iOS 引擎、下载权重并生成 Xcode 工程

```bash
cd KataWeiqi-iOS
chmod +x scripts/*.sh scripts/*.py

# 默认下载 b18c384nbt（约 98MB，iPhone 18 Pro 上极快且稳压职业九段）
./scripts/setup_katago_ios.sh

# 如果想要更极致的权重，也可以指定：
# ./scripts/setup_katago_ios.sh b28   # b28c512nbt (~250MB, Elo ~14107)
# ./scripts/setup_katago_ios.sh tf3   # 2026 最新 Transformer TF3 (~260MB, Elo ~14633)
```

> **提示**：如果你只想先预览界面效果而暂不编译 KataGo，可以直接运行 `xcodegen generate && open KataWeiqi.xcodeproj`——App 内置了演示回退模式，编译零报错。

### 3. 安装到你的 iPhone 18 Pro

1. 打开生成的 Xcode 工程：
   ```bash
   open KataWeiqi.xcodeproj
   ```
2. 在左侧选中 `KataWeiqi` 工程 → `Signing & Capabilities` → `Team` 选择你的 **Apple ID（免费个人开发者账号即可）**，把 `Bundle Identifier` 改为唯一值（如 `com.yourname.KataWeiqi`）。
3. 用数据线连接你的 **iPhone 18 Pro**（并在手机「设置 → 隐私与安全性 → 开发者模式」中开启开发者模式）。
4. 顶部设备栏选择你的 iPhone 18 Pro，按 **`⌘ + R`** 编译并安装！
5. 首次打开若提示「未受信任的开发者」，前往手机「设置 → 通用 → VPN 与设备管理」信任你的开发者证书即可。

---

## 直接发布上架到 Apple App Store / TestFlight

工程已内置全部 App Store 审核合规项（1024×1024 无透明通道图标、[`PrivacyInfo.xcprivacy`](KataWeiqi/Resources/PrivacyInfo.xcprivacy)、`ITSAppUsesNonExemptEncryption=false`、Metal 后台安全保护、内置开源协议与隐私页）。

### 方式 A：在你的 Mac 上一键上传到 App Store Connect

```bash
export APPLE_TEAM_ID="你的10位TeamID"
export APP_BUNDLE_ID="com.yourname.KataWeiqi"
export ASC_KEY_ID="你的AppStoreConnect_KeyID"
export ASC_ISSUER_ID="你的IssuerID"
export ASC_KEY_PATH="/path/to/AuthKey_XXXXXX.p8"

./scripts/release_appstore.sh
```
> 若不配置 API Key，直接运行后脚本也会自动完成 Archive 并弹出 Xcode Organizer，点两下「Distribute App → App Store Connect」即可上传。

### 方式 B：GitHub Actions 云端 macOS 全自动打包并提交苹果
将仓库推送到 GitHub 后，在仓库 `Settings → Secrets` 配置 `APPLE_TEAM_ID`、`APP_BUNDLE_ID`、`ASC_KEY_ID`、`ASC_ISSUER_ID`、`ASC_KEY_BASE64`、`DIST_CERT_P12_BASE64`、`DIST_CERT_PASSWORD`，触发 [`.github/workflows/ios-appstore.yml`](.github/workflows/ios-appstore.yml) 即可自动编译 KataGo、打包签名并上传至 TestFlight / App Store Connect。

上架所需的商店文案、关键词、隐私问卷答案与审核备注已全部写好在 [`AppStore/APP_STORE_METADATA.md`](AppStore/APP_STORE_METADATA.md) 与 [`AppStore/PRIVACY_POLICY.md`](AppStore/PRIVACY_POLICY.md) 中，直接复制粘贴即可提交审核。

---

## 工程目录结构

```text
KataWeiqi-iOS/
├── project.yml                         # XcodeGen 工程配置
├── scripts/
│   ├── setup_katago_ios.sh             # 一键拉取并交叉编译 KataGo Metal+ANE iOS 静态库
│   ├── patch_katago_ios.py             # 自动适配 KataGo CMakeLists.txt 为 iOS 静态库
│   └── download_model.sh               # 一键下载官方 .bin.gz 权重 (b18 / b28 / tf3)
├── KataWeiqi/
│   ├── App/KataWeiqiApp.swift          # App 入口
│   ├── Models/
│   │   ├── GoTypes.swift               # 围棋基础类型、GTP/SGF 坐标转换、棋力档位
│   │   └── AnalysisModels.swift        # KataGo Analysis JSON 协议模型
│   ├── Engine/
│   │   ├── GoBoardEngine.swift         # 完整围棋规则引擎（提子/禁自杀/Zobrist 打劫）
│   │   ├── SGFCodec.swift              # SGF 棋谱编解码器
│   │   ├── KataGoEngineService.swift   # 流式分析服务 + 热更新权重扫描
│   │   ├── GameViewModel.swift         # 对弈/复盘/胜率曲线主控制器
│   │   └── StoneSoundPlayer.swift      # 程序化木盘落子音效与触感反馈
│   ├── Bridge/
│   │   ├── KataWeiqi-Bridging-Header.h
│   │   ├── KataGoBridge.h
│   │   └── KataGoBridge.mm             # C++ streambuf 零干扰桥接 MainCmds::analysis
│   ├── Views/
│   │   ├── ContentView.swift           # 主工作台
│   │   ├── GoBoardView.swift           # Canvas 榧木棋盘 + 防误触 + Top-3 + PV + 热力图
│   │   ├── AnalysisPanelView.swift     # 胜率条、目差与前 3 推荐选点卡片
│   │   ├── WinrateChartView.swift      # 交互式胜率曲线与恶手标记
│   │   ├── ControlBarView.swift        # 复盘/对局底部工具栏
│   │   ├── NewGameSheet.swift          # 新局与棋力配置
│   │   └── SGFModalView.swift          # SGF 导入导出弹窗
│   └── Resources/
│       └── katago_ios.cfg              # iPhone 18 Pro 专属调优配置
└── Tests/
    └── verify_logic.py                 # 自动化规则、协议与补丁脚本校验套件
```
