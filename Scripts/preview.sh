#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build docs
sources=(Sources/*.swift)
sources=(${sources:#Sources/Server.swift})
sources=(${sources:#Sources/Turnleaf.swift})
swiftc -swift-version 5 -module-cache-path .build/modules "$sources[@]" Tests/Mock.swift Tests/Preview.swift -o .build/preview
.build/preview -AppleLanguages '(en)'
