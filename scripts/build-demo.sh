#!/bin/bash
# 构建独立的离线演示包。只复制宿主，不注册 WidgetKit 扩展，也不使用正式包的 URL scheme。
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build"
derived="$out/DemoDerivedData"
mkdir -p "$out"
staging=$(mktemp -d "$out/.demo.XXXXXX")
trap 'rm -rf "$staging"' EXIT
bundle="$staging/Hourcade Demo.app"
xcodebuild -quiet -project Hourcade.xcodeproj -scheme Hourcade -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$derived" \
    -clonedSourcePackagesDirPath "$PWD/DerivedData/SourcePackages" \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) HOURCADE_DEMO' \
    CODE_SIGNING_ALLOWED=NO build
source="$derived/Build/Products/Debug/Hourcade.app/Contents"
mkdir -p "$bundle/Contents"
for part in Info.plist MacOS Frameworks Resources; do
    ditto "$source/$part" "$bundle/Contents/$part"
done
plist="$bundle/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string dev.acerola.HourcadeDemo "$plist"
plutil -replace CFBundleName -string "Hourcade Demo" "$plist"
plutil -replace LSUIElement -bool false "$plist"
plutil -remove HourcadeAppGroup "$plist"
plutil -remove CFBundleURLTypes "$plist" 2>/dev/null || true
codesign --force --deep --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
ditto "$bundle" "$out/Hourcade Demo.app"
echo "$out/Hourcade Demo.app"
