#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
sources=()
for file in Sources/*.swift
do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" "${sources[@]}" Tests/main.swift -o build/ShelfTests
build/ShelfTests
