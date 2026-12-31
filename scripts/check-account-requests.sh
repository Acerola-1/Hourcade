#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
check_dir="$(mktemp -d "${TMPDIR:-/tmp}/hourcade-account-check.XXXXXX")"
trap 'rm -rf "$check_dir"' EXIT
swiftc -swift-version 6 -module-cache-path "$check_dir/modules" \
  -o "$check_dir/check" Hourcade/App/AccountRequestFailure.swift tests/AccountRequestScenarios.swift
"$check_dir/check"
