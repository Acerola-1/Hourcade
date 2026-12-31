#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
check_dir="$(mktemp -d "${TMPDIR:-/tmp}/hourcade-browser-auth.XXXXXX")"
trap 'rm -rf "$check_dir"' EXIT
swiftc -swift-version 6 -module-cache-path "$check_dir/modules" \
  -o "$check_dir/check" \
  Hourcade/Shared/GameSnapshot.swift Hourcade/Shared/PlatformSnapshots.swift \
  Hourcade/App/AccountRequestFailure.swift Hourcade/App/NintendoAPI.swift Hourcade/App/PSNAPI.swift \
  Hourcade/App/BrowserAuthorization.swift Hourcade/App/NintendoWebLogin.swift Hourcade/App/PSNWebLogin.swift \
  tests/BrowserAuthorizationScenarios.swift
"$check_dir/check"
