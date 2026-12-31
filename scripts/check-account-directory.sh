#!/bin/bash
# 使用离线演示的数据源、临时偏好与测试发布器，不调用真实账号接口。
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$(mktemp -d "${TMPDIR:-/tmp}/hourcade-directory.XXXXXX")"
trap 'rm -rf "$dir"' EXIT
sparkle="$(find -L DerivedData/SourcePackages/artifacts -name Sparkle.framework -type d | head -n 1)"
if [[ -z "$sparkle" ]]; then
  echo '请先在 DerivedData/SourcePackages 中解析 Sparkle 依赖。' >&2
  exit 1
fi
sources=()
for f in Hourcade/App/*.swift; do
  [[ "$f" == */HourcadeApp.swift ]] || sources+=("$f")
done
framework="$PWD/$(dirname "$sparkle")"
swiftc -swift-version 6 -D HOURCADE_DEMO -parse-as-library -F "$framework" \
  -Xlinker -rpath -Xlinker "$framework" "${sources[@]}" Hourcade/Shared/*.swift \
  tests/AccountDirectoryScenarios.swift -o "$dir/check"
"$dir/check"
