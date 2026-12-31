#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
sources=(Sources/*.swift)
sources=(${sources:#Sources/Server.swift})
sources=(${sources:#Sources/Turnleaf.swift})
swiftc -swift-version 5 -module-cache-path .build/modules "$sources[@]" Tests/Mock.swift Tests/checkConflict.swift -o .build/tests
.build/tests
