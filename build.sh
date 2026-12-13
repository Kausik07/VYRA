#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
compiler=(xcrun swiftc -swift-version 5 -module-cache-path .build/cache)
if [[ "${1:-}" == "test" ]]; then
    base=(Sources/Health.swift Sources/GoogleAccount.swift Sources/GoogleMetrics.swift)
    for name in AccountTest SyncTests; do
        "${compiler[@]}" "${base[@]}" "Tests/$name.swift" -o ".build/$name"
        ".build/$name"
    done
    sed '/^@main struct VYRA/,$d' Sources/VYRA.swift > .build/NoApp.swift
    "${compiler[@]}" "${base[@]}" Sources/{Mark,Design,Healthspan,Live,Local,Overview}.swift .build/NoApp.swift Tests/OverviewTests.swift -o .build/OverviewTests
    .build/OverviewTests
    exit
fi
app=.build/VYRA.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp Resources/VYRA.icns "$app/Contents/Resources/"
"${compiler[@]}" Sources/*.swift -o "$app/Contents/MacOS/VYRA"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
