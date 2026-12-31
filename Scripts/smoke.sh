#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
files=(Sources/*.swift)
files=(${files:#Sources/Turnleaf.swift})
swiftc -swift-version 5 -module-cache-path .build/modules "$files[@]" Tests/Handshake.swift -o .build/handshake
scratch=$(mktemp -d "$PWD/.build/smoke.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
CODEX_HOME="$scratch" .build/handshake
