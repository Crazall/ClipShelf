#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
temp_dir=$(mktemp -d)
trap 'rm -rf "$temp_dir"' EXIT

swiftc -parse-as-library Sources/ClipShelf/ClipboardStore.swift Sources/ClipShelf/ShelfState.swift \
    Tests/ClipboardStoreTests.swift -o "$temp_dir/tests"
"$temp_dir/tests"
