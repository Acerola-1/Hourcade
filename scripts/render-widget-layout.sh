#!/bin/bash
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# != 2 ]]; then
  printf '用法: bash scripts/render-widget-layout.sh 输出目录 Widget扩展Resources目录\n' >&2
  exit 2
fi
check_dir="$(mktemp -d "${TMPDIR:-/tmp}/hourcade-layout-check.XXXXXX")"
trap 'rm -rf "$check_dir"' EXIT
swiftc -swift-version 6 -parse-as-library -D HOURCADE_DEMO -module-cache-path "$check_dir/modules" \
  -o "$check_dir/render" \
  "$repo_root/Hourcade/Shared/GameSnapshot.swift" \
  "$repo_root/Hourcade/Shared/PlatformSnapshots.swift" \
  "$repo_root/Hourcade/Shared/WidgetOptions.swift" \
  "$repo_root/Hourcade/Shared/DemoLibrary.swift" \
  "$repo_root/Hourcade/Shared/AggregateCards.swift" \
  "$repo_root/tests/WidgetLayoutScenarios.swift"
"$check_dir/render" "$1" "$2"
