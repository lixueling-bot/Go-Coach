#!/usr/bin/env python3
"""
KataWeiqi-iOS 离线自检套件：
1. 校验 Info.plist 与 project.yml 合法性
2. 校验所有 Shell 脚本语法 (bash -n)
3. 对 patch_katago_ios.py 进行端到端仿真补丁与幂等性测试（模拟 KataGo v1.19.0 CMakeLists.txt）
4. 静态扫描所有 Swift / Objective-C++ 源文件：括号匹配、桥接符号与核心类型一致性
"""

import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def check_plist() -> None:
    plist_path = ROOT / "KataWeiqi" / "Info.plist"
    with plist_path.open("rb") as f:
        data = plistlib.load(f)
    assert data["CFBundleDisplayName"] == "弈九段"
    assert data["UIFileSharingEnabled"] is True
    assert data["LSRequiresIPhoneOS"] is True
    print("[PASS] Info.plist XML 格式与 iPhone 配置项校验通过")


def check_shell_scripts() -> None:
    for script in sorted((ROOT / "scripts").glob("*.sh")):
        res = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
        assert res.returncode == 0, f"{script.name} 语法错误:\n{res.stderr}"
    print("[PASS] scripts/*.sh Bash 语法检查通过")


def check_cmake_patcher() -> None:
    sample_cmake = """
cmake_minimum_required(VERSION 3.18.2)
if(APPLE)
  # Fix linking on 10.14+.
  if(IS_DIRECTORY /usr/local/include)
    include_directories(/usr/local/include)
  endif()
endif()
if(USE_BACKEND STREQUAL "METAL")
  if (NOT CMAKE_OSX_SYSROOT)
    execute_process(COMMAND xcrun --show-sdk-path OUTPUT_VARIABLE CMAKE_OSX_SYSROOT OUTPUT_STRIP_TRAILING_WHITESPACE)
  endif()
  set(CMAKE_OSX_DEPLOYMENT_TARGET 13.0)
  if(NOT CMAKE_Swift_FLAGS MATCHES "-target " AND NOT CMAKE_Swift_COMPILER_TARGET)
    string(APPEND CMAKE_Swift_FLAGS " -target ${swiftTargetArch}-apple-macosx${CMAKE_OSX_DEPLOYMENT_TARGET}")
  endif()
endif()
add_executable(katago
  core/global.cpp
  command/analysis.cpp
  main.cpp
)
"""
    with tempfile.TemporaryDirectory() as td:
        cmake_file = Path(td) / "CMakeLists.txt"
        cmake_file.write_text(sample_cmake, encoding="utf-8")

        patcher = ROOT / "scripts" / "patch_katago_ios.py"
        # 第一次打补丁
        r1 = subprocess.run([sys.executable, str(patcher), str(cmake_file)], capture_output=True, text=True)
        assert r1.returncode == 0, f"补丁执行失败:\n{r1.stdout}\n{r1.stderr}"
        out = cmake_file.read_text(encoding="utf-8")

        assert "if(APPLE AND NOT IOS)" in out
        assert "arm64-apple-ios${CMAKE_OSX_DEPLOYMENT_TARGET}" in out
        assert "xcrun --sdk iphoneos --show-sdk-path" in out
        assert "add_library(katago STATIC" in out
        assert "# main.cpp removed for iOS static library" in out
        assert "KATAGO_IOS_STATIC_PATCHED" in out

        # 第二次运行验证幂等性
        r2 = subprocess.run([sys.executable, str(patcher), str(cmake_file)], capture_output=True, text=True)
        assert r2.returncode == 0
        assert cmake_file.read_text(encoding="utf-8") == out
    print("[PASS] patch_katago_ios.py 补丁转换与幂等性测试通过")


def check_balanced_delimiters(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    # 简易跳过字符串与单行/多行注释，检查花括号平衡
    i = 0
    n = len(text)
    depth = 0
    in_line_comment = False
    in_block_comment = False
    in_string = False

    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
            i += 1
            continue
        if in_block_comment:
            if ch == "*" and nxt == "/":
                in_block_comment = False
                i += 2
            else:
                i += 1
            continue
        if in_string:
            if ch == "\\":
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue

        if ch == "/" and nxt == "/":
            in_line_comment = True
            i += 2
            continue
        if ch == "/" and nxt == "*":
            in_block_comment = True
            i += 2
            continue
        if ch == '"':
            in_string = True
            i += 1
            continue

        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            assert depth >= 0, f"{path.name}: 多余的 '}}'"
        i += 1

    assert depth == 0, f"{path.name}: 花括号未闭合 (余量={depth})"


def check_sources() -> None:
    swift_files = sorted((ROOT / "KataWeiqi").rglob("*.swift"))
    mm_files = sorted((ROOT / "KataWeiqi").rglob("*.mm"))
    assert len(swift_files) >= 12, f"期望至少 12 个 Swift 文件，实际 {len(swift_files)}"
    assert len(mm_files) == 1, "期望 1 个 Objective-C++ 桥接文件"

    for f in swift_files + mm_files:
        check_balanced_delimiters(f)

    # 校验 GTP 坐标表确实跳过了字母 I（经典围棋坐标规范）
    go_types = (ROOT / "KataWeiqi" / "Models" / "GoTypes.swift").read_text(encoding="utf-8")
    assert 'Array("ABCDEFGHJKLMNOPQRST")' in go_types
    assert '"I"' not in 'ABCDEFGHJKLMNOPQRST'

    # 校验 Bridge 确实对接了 MainCmds::analysis 并支持 KATAGO_LINKED 宏
    bridge_mm = (ROOT / "KataWeiqi" / "Bridge" / "KataGoBridge.mm").read_text(encoding="utf-8")
    assert "MainCmds::analysis" in bridge_mm
    assert "KATAGO_LINKED" in bridge_mm

    print(f"[PASS] 共 {len(swift_files)} 个 Swift 文件与 {len(mm_files)} 个 Obj-C++ 文件静态校验通过")


def check_appstore_assets() -> None:
    # 1. PrivacyInfo.xcprivacy
    privacy_path = ROOT / "KataWeiqi" / "Resources" / "PrivacyInfo.xcprivacy"
    with privacy_path.open("rb") as f:
        priv = plistlib.load(f)
    assert priv["NSPrivacyTracking"] is False
    assert priv["NSPrivacyCollectedDataTypes"] == []
    assert len(priv["NSPrivacyAccessedAPITypes"]) >= 2

    # 2. ExportOptions.plist
    export_path = ROOT / "AppStore" / "ExportOptions.plist"
    with export_path.open("rb") as f:
        exp = plistlib.load(f)
    assert exp["method"] == "app-store-connect"

    # 3. Info.plist 出口合规标记
    with (ROOT / "KataWeiqi" / "Info.plist").open("rb") as f:
        info = plistlib.load(f)
    assert info.get("ITSAppUsesNonExemptEncryption") is False

    # 4. App Store 1024x1024 无透明通道图标（直接解析 PNG IHDR 头，零第三方依赖）
    icon_path = ROOT / "KataWeiqi" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"
    assert icon_path.is_file(), "缺少 1024x1024 AppIcon"
    raw = icon_path.read_bytes()
    assert raw[:8] == b"\x89PNG\r\n\x1a\n" and raw[12:16] == b"IHDR", "AppIcon 不是合法 PNG 文件"
    import struct
    width, height, _bit_depth, color_type = struct.unpack(">IIBB", raw[16:26])
    assert (width, height) == (1024, 1024), f"AppIcon 尺寸错误: {(width, height)}"
    assert color_type == 2, f"AppIcon 不能包含 Alpha 透明通道（color_type 须为 2/RGB，实际={color_type}）"

    # 5. Metal 后台生命周期保护
    vm_src = (ROOT / "KataWeiqi" / "Engine" / "GameViewModel.swift").read_text(encoding="utf-8")
    assert "handleScenePhaseChange" in vm_src
    content_src = (ROOT / "KataWeiqi" / "Views" / "ContentView.swift").read_text(encoding="utf-8")
    assert "scenePhase" in content_src

    # 6. App Store 发布脚本与 CI 工作流
    assert (ROOT / "scripts" / "release_appstore.sh").is_file()
    assert (ROOT / ".github" / "workflows" / "ios-appstore.yml").is_file()
    assert (ROOT / "AppStore" / "APP_STORE_METADATA.md").is_file()
    assert (ROOT / "AppStore" / "PRIVACY_POLICY.md").is_file()

    print("[PASS] App Store 图标、隐私清单、出口合规、Metal 后台保护与发布流水线校验通过")


def main() -> int:
    check_plist()
    check_shell_scripts()
    check_cmake_patcher()
    check_sources()
    check_appstore_assets()
    print("\n✅ 所有离线与 App Store 上架合规校验全部通过！")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
