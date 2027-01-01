#!/usr/bin/env python3
"""
精准修补 KataGo/cpp/CMakeLists.txt，使其支持在 macOS 上交叉编译为 iOS arm64 静态库
（USE_BACKEND=METAL，启用 Metal MPSGraph GPU + CoreML/ANE 混合推理）。

不修改任何围棋算法与推理逻辑，仅做三处平台适配：
1. 在 IOS 交叉编译时不注入 macOS 宿主机的 /usr/local 头文件/库路径。
2. 在 USE_BACKEND=METAL 且为 IOS 时，使用 arm64-apple-ios17.0 作为 Swift target，
   而不是硬编码的 macOS 13.0 target。
3. 将原本的 `add_executable(katago ...)` 改为静态库 `add_library(katago_ios STATIC ...)`
   并剔除 `main.cpp`（避免与 iOS App 的 `@main` 入口符号冲突）。
"""

import re
import sys
from pathlib import Path


def patch_cmakelists(cmake_path: Path) -> None:
    src = cmake_path.read_text(encoding="utf-8")
    if "KATAGO_IOS_STATIC_PATCHED" in src:
        print(f"[patch_katago_ios] 已打过补丁，跳过：{cmake_path}")
        return

    patched = src

    # 1. 仅在非 iOS 的 Apple 平台加入 /usr/local
    patched = patched.replace(
        "if(APPLE)\n  # Fix linking on 10.14+.",
        "if(APPLE AND NOT IOS)\n  # Fix linking on 10.14+.",
    )
    patched = patched.replace(
        "if(APPLE)\n  if(IS_DIRECTORY /usr/local/include)",
        "if(APPLE AND NOT IOS)\n  if(IS_DIRECTORY /usr/local/include)",
    )

    # 2. Metal 后端 Swift target 与部署版本适配 iOS arm64
    mac_deploy_snippet = "set(CMAKE_OSX_DEPLOYMENT_TARGET 13.0)"
    ios_deploy_snippet = (
        "if(IOS)\n"
        "    if(NOT CMAKE_OSX_DEPLOYMENT_TARGET)\n"
        "      set(CMAKE_OSX_DEPLOYMENT_TARGET 17.0)\n"
        "    endif()\n"
        "  else()\n"
        "    set(CMAKE_OSX_DEPLOYMENT_TARGET 13.0)\n"
        "  endif()"
    )
    if mac_deploy_snippet in patched:
        patched = patched.replace(mac_deploy_snippet, ios_deploy_snippet, 1)

    mac_swift_target = 'string(APPEND CMAKE_Swift_FLAGS " -target ${swiftTargetArch}-apple-macosx${CMAKE_OSX_DEPLOYMENT_TARGET}")'
    ios_swift_target = (
        'if(IOS)\n'
        '      if(CMAKE_OSX_SYSROOT MATCHES "Simulator")\n'
        '        string(APPEND CMAKE_Swift_FLAGS " -target arm64-apple-ios${CMAKE_OSX_DEPLOYMENT_TARGET}-simulator")\n'
        '      else()\n'
        '        string(APPEND CMAKE_Swift_FLAGS " -target arm64-apple-ios${CMAKE_OSX_DEPLOYMENT_TARGET}")\n'
        '      endif()\n'
        '    else()\n'
        '      string(APPEND CMAKE_Swift_FLAGS " -target ${swiftTargetArch}-apple-macosx${CMAKE_OSX_DEPLOYMENT_TARGET}")\n'
        '    endif()'
    )
    if mac_swift_target in patched:
        patched = patched.replace(mac_swift_target, ios_swift_target, 1)

    # 3. 避免在 iOS 构建时把 xcrun --show-sdk-path 误设为 macOS SDK
    mac_sdk_probe = "execute_process(COMMAND xcrun --show-sdk-path OUTPUT_VARIABLE CMAKE_OSX_SYSROOT OUTPUT_STRIP_TRAILING_WHITESPACE)"
    ios_sdk_probe = (
        'if(IOS)\n'
        '      execute_process(COMMAND xcrun --sdk iphoneos --show-sdk-path OUTPUT_VARIABLE CMAKE_OSX_SYSROOT OUTPUT_STRIP_TRAILING_WHITESPACE)\n'
        '    else()\n'
        '      execute_process(COMMAND xcrun --show-sdk-path OUTPUT_VARIABLE CMAKE_OSX_SYSROOT OUTPUT_STRIP_TRAILING_WHITESPACE)\n'
        '    endif()'
    )
    if mac_sdk_probe in patched:
        patched = patched.replace(mac_sdk_probe, ios_sdk_probe, 1)

    # 4. 将 add_executable(katago ...) 替换为 add_library(katago STATIC ...) 并移除 main.cpp
    exec_pattern = re.compile(r"add_executable\s*\(\s*katago\b", re.MULTILINE)
    if not exec_pattern.search(patched):
        raise RuntimeError("未在 CMakeLists.txt 中找到 add_executable(katago ...)，请检查 KataGo 版本")

    patched = exec_pattern.sub("add_library(katago STATIC", patched, count=1)

    # 在 add_library(katago STATIC ... ) 列表中剔除独立的 main.cpp（保留 main.h 及其他命令文件）
    patched = re.sub(r"(?m)^(\s*)main\.cpp(\s*)$", r"\1# main.cpp removed for iOS static library\2", patched, count=1)

    # 在文件末尾追加标记注释
    patched += "\n# KATAGO_IOS_STATIC_PATCHED\n"

    backup_path = cmake_path.with_suffix(".txt.orig")
    if not backup_path.exists():
        backup_path.write_text(src, encoding="utf-8")

    cmake_path.write_text(patched, encoding="utf-8")
    print(f"[patch_katago_ios] 成功修补：{cmake_path}")


def main() -> int:
    if len(sys.argv) != 2:
        print(f"用法: {sys.argv[0]} <path/to/KataGo/cpp/CMakeLists.txt>", file=sys.stderr)
        return 1
    cmake_path = Path(sys.argv[1])
    if not cmake_path.is_file():
        print(f"找不到文件: {cmake_path}", file=sys.stderr)
        return 1
    patch_cmakelists(cmake_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
