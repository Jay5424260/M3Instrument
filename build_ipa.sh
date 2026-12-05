#!/bin/bash
# M3Instrument 一键构建脚本 —— 在 macOS 上运行（需要 Xcode 15+）
# 用法：
#   1. 先装 xcodegen：brew install xcodegen
#   2. 在 ExportOptions.plist 里填你的 DEVELOPMENT_TEAM
#   3. ./build_ipa.sh          （连着 iPhone 时自动安装）
set -euo pipefail
cd "$(dirname "$0")"

echo "==> 1/4 生成 Xcode 工程"
xcodegen

echo "==> 2/4 归档构建"
xcodebuild -project M3Instrument.xcodeproj \
  -scheme M3Instrument \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/M3Instrument.xcarchive \
  archive | tail -5

echo "==> 3/4 导出 IPA"
xcodebuild -exportArchive \
  -archivePath build/M3Instrument.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/out | tail -5

echo "==> 4/4 完成"
ls -la build/out/
echo "IPA: build/out/M3Instrument.ipa"
echo
echo "安装到已连接的 iPhone（可选）："
echo "  xcrun devicectl list devices"
echo "  xcrun devicectl device install app --device <UDID> build/out/M3Instrument.ipa"
