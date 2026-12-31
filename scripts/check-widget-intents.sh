#!/bin/bash
# 编译系统参数及时间线实现。去掉扩展的 @main，以测试入口驱动真正的 AppIntent 类型。
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$(mktemp -d "${TMPDIR:-/tmp}/hourcade-intents.XXXXXX")"
trap 'rm -rf "$dir"' EXIT
sed '/^@main/,$d' Hourcade/Widgets/HourcadeWidgets.swift > "$dir/WidgetTypes.swift"
swiftc -swift-version 6 -parse-as-library -D HOURCADE_DEMO Hourcade/Shared/*.swift \
    "$dir/WidgetTypes.swift" tests/WidgetIntentScenarios.swift -o "$dir/check"
"$dir/check"
