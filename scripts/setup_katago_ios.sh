#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# KataWeiqi iOS - Mac 一键编译 KataGo (Metal GPU + CoreML/ANE) 并生成 Xcode 工程
#
# 运行环境要求（在你的 Mac 上执行）:
#   - Xcode 16+ (已执行 sudo xcode-select -s /Applications/Xcode.app)
#   - Homebrew 工具: brew install cmake ninja xcodegen
#
# 用法:
#   ./scripts/setup_katago_ios.sh          # 编译真机 arm64 并下载默认 b18 权重，生成 Xcode 工程
#   ./scripts/setup_katago_ios.sh b28      # 同上，但下载更重的 b28 权重
# ==============================================================================

MODEL_PRESET="${1:-b18}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
KATAGO_DIR="${PROJECT_ROOT}/ThirdParty/KataGo"
BUILD_DIR="${PROJECT_ROOT}/ThirdParty/build-ios-arm64"
OUTPUT_LIB_DIR="${PROJECT_ROOT}/ThirdParty/KataGoLib"
COMBINED_LIB="${OUTPUT_LIB_DIR}/libkatago_ios_combined.a"

echo "============================================================"
echo " 弈九段 (KataWeiqi) · iPhone 18 Pro 真机环境一键构建"
echo "============================================================"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "❌ 此脚本需要在 macOS (配备 Xcode) 上运行，用于交叉编译 iOS Metal 引擎并打开 Xcode。"
  exit 1
fi

for cmd in git cmake ninja python3 xcrun libtool; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "❌ 缺少依赖工具: ${cmd}"
    echo "   请先执行: brew install cmake ninja xcodegen"
    exit 1
  fi
done

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "⚠️ 未检测到 xcodegen，正在尝试通过 Homebrew 安装..."
  brew install xcodegen
fi

if [[ -f "${COMBINED_LIB}" ]]; then
  echo ">>> [1-3/5] 命中已编译静态库缓存：${COMBINED_LIB} ($(du -h "${COMBINED_LIB}" | awk '{print $1}'))，跳过编译。"
else
  # 1. 拉取 KataGo 官方源码（最新支持 Metal GPU + CoreML/ANE 的版本）
  if [[ ! -d "${KATAGO_DIR}/.git" ]]; then
    echo ">>> [1/5] 正在克隆 KataGo 官方仓库..."
    mkdir -p "${PROJECT_ROOT}/ThirdParty"
    git clone --depth 1 https://github.com/lightvector/KataGo.git "${KATAGO_DIR}"
  else
    echo ">>> [1/5] 检测到已有 KataGo 源码目录，跳过克隆。"
  fi

  # 2. 为 KataGo CMakeLists.txt 应用 iOS 静态库补丁
  echo ">>> [2/5] 正在适配 KataGo CMakeLists.txt 为 iOS arm64 静态库..."
  python3 "${SCRIPT_DIR}/patch_katago_ios.py" "${KATAGO_DIR}/cpp/CMakeLists.txt"

  # 3. 交叉编译 KataGo (iOS arm64 + Metal MPSGraph)
  echo ">>> [3/5] 正在交叉编译 KataGo iOS arm64 (USE_BACKEND=METAL)..."
  IOS_SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
  IOS_SWIFTC="$(xcrun --sdk iphoneos -f swiftc)"
  rm -rf "${BUILD_DIR}"
  mkdir -p "${BUILD_DIR}"

  cmake -S "${KATAGO_DIR}/cpp" -B "${BUILD_DIR}" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_SYSTEM_PROCESSOR=arm64 \
    -DCMAKE_OSX_SYSROOT="${IOS_SDK_PATH}" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DCMAKE_HAVE_LIBC_PTHREAD=1 \
    -DCMAKE_USE_PTHREADS_INIT=1 \
    -DCMAKE_Swift_COMPILER="${IOS_SWIFTC}" \
    -DCMAKE_Swift_COMPILER_TARGET=arm64-apple-ios17.0 \
    -DCMAKE_Swift_FLAGS="-target arm64-apple-ios17.0 -sdk ${IOS_SDK_PATH}" \
    -DUSE_BACKEND=METAL \
    -DNO_LIBZIP=1 \
    -DNO_GIT_REVISION=1 \
    -DBUILD_DISTRIBUTED=0

  cmake --build "${BUILD_DIR}" --target katago -j "$(sysctl -n hw.ncpu)"

  # 合并所有生成的静态库为单个 libkatago_ios_combined.a 方便 Xcode 链接
  echo ">>> 正在打包合并 iOS 静态库..."
  mkdir -p "${OUTPUT_LIB_DIR}"
  STATIC_LIBS=()
  while IFS= read -r lib; do
    STATIC_LIBS+=("${lib}")
  done < <(find "${BUILD_DIR}" -name "*.a" -type f)

  if [[ ${#STATIC_LIBS[@]} -eq 0 ]]; then
    echo "❌ 编译完成但未找到生成的 .a 静态库，请检查上方 CMake 输出。"
    exit 1
  fi

  libtool -static -o "${COMBINED_LIB}" "${STATIC_LIBS[@]}"
  echo "✅ 已生成统一静态库：${COMBINED_LIB} ($(du -h "${COMBINED_LIB}" | awk '{print $1}'))"
fi

# 4. 下载 KataGo 预训练神经网络权重
if [[ ! -f "${PROJECT_ROOT}/KataWeiqi/Resources/Models/katago_model.bin.gz" ]]; then
  echo ">>> [4/5] 正在下载 KataGo 开源权重 (${MODEL_PRESET})..."
  bash "${SCRIPT_DIR}/download_model.sh" "${MODEL_PRESET}"
else
  echo ">>> [4/5] 检测到本地已有权重文件，跳过下载。"
fi

# 5. 更新 project.yml 链接真实 KataGo 静态库并生成 Xcode 工程
echo ">>> [5/5] 正在生成开启真实 KataGo Metal 引擎的 Xcode 工程..."
cat > "${PROJECT_ROOT}/project.yml" <<'YAML'
name: KataWeiqi
options:
  bundleIdPrefix: com.local.weiqi
  deploymentTarget:
    iOS: "17.0"
  xcodeVersion: "16.0"
  developmentLanguage: zh-Hans

settings:
  base:
    SWIFT_VERSION: "5.9"
    CLANG_CXX_LANGUAGE_STANDARD: "c++17"
    CLANG_CXX_LIBRARY: "libc++"
    IPHONEOS_DEPLOYMENT_TARGET: "17.0"
    TARGETED_DEVICE_FAMILY: "1"
    SUPPORTS_MACCATALYST: NO

targets:
  KataWeiqi:
    type: application
    platform: iOS
    sources:
      - path: KataWeiqi
        excludes:
          - "**/.gitkeep"
          - "Resources/Models/**"
          - "Resources/katago_ios.cfg"
          - "Resources/PrivacyInfo.xcprivacy"
      - path: KataWeiqi/Resources/katago_ios.cfg
        buildPhase: resources
      - path: KataWeiqi/Resources/PrivacyInfo.xcprivacy
        buildPhase: resources
      - path: KataWeiqi/Resources/Models
        type: folder
        buildPhase: resources
    settings:
      base:
        INFOPLIST_FILE: KataWeiqi/Info.plist
        PRODUCT_BUNDLE_IDENTIFIER: com.local.weiqi.KataWeiqi
        PRODUCT_NAME: KataWeiqi
        TARGETED_DEVICE_FAMILY: "1"
        MARKETING_VERSION: "1.0.0"
        CURRENT_PROJECT_VERSION: "1"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        CODE_SIGN_STYLE: Automatic
        SWIFT_OBJC_BRIDGING_HEADER: KataWeiqi/Bridge/KataWeiqi-Bridging-Header.h
        ENABLE_BITCODE: NO
        GCC_PREPROCESSOR_DEFINITIONS:
          - "$(inherited)"
          - "KATAGO_LINKED=1"
        LIBRARY_SEARCH_PATHS:
          - "$(inherited)"
          - "$(PROJECT_DIR)/ThirdParty/KataGoLib"
        OTHER_LDFLAGS:
          - "$(inherited)"
          - "-lkatago_ios_combined"
          - "-ObjC"
    dependencies:
      - sdk: AVFoundation.framework
      - sdk: Metal.framework
      - sdk: MetalPerformanceShaders.framework
      - sdk: MetalPerformanceShadersGraph.framework
      - sdk: CoreML.framework
      - sdk: Accelerate.framework
      - sdk: libz.tbd
      - sdk: libc++.tbd
YAML

cd "${PROJECT_ROOT}"
xcodegen generate

echo ""
echo "============================================================"
echo " 🎉 全部构建完成！"
echo " 下一步："
echo "   1. 运行: open ${PROJECT_ROOT}/KataWeiqi.xcodeproj"
echo "   2. 在 Signing & Capabilities 中选择你的 Apple ID 个人团队"
echo "   3. 连接 iPhone 18 Pro，按 Cmd + R 直接编译安装真机！"
echo "============================================================"
